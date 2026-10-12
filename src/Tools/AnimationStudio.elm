port module Tools.AnimationStudio exposing (main)

{-| A small standalone viewer for DeloresDev's real animation assets —
separate from the actual game (`Main.elm`).
Loads the real `Animation/DeloresAnimation.json` rig and the real
`SpriteSheets/Delores.json` atlas over HTTP, and renders the picked
animation using CSS alone (`background-position` cropping a `<div>`
against the real `SpriteSheets/Delores.png`) — no WebGL, no `elm-canvas`,
deliberately, since CSS clipping alone already proved out fine against
real trimmed art (confirmed live, screenshotted, with `"stand_front"`,
before this picker/playback pass existed).

Needs an HTTP origin, not `file://` — this fetches real files, so run it via

    npm run animation

then open `animation-studio.html` at whatever origin `elm-watch` prints
(it picks a free port each run, so there's no fixed URL to hardcode here).

**Layout**: a toolbar (animation picker far left, play/stop far right),
a composited character preview, and a scrollable layer list below it —
one row per layer, each a strip of small per-frame thumbnails with the
current (playing) frame highlighted. Defaults to `"stand_front"` on load,
same as the first pass.

**Renders only two layers in the composited preview: `body` and
`head1`** (out of however many the picked animation actually has) — not
an arbitrary trim, `head1`..`head6` are mutually-exclusive lip-sync
mouth-shape alternatives (confirmed against the real `engines/twp`
source, see `Engine.Animation`'s own doc), so showing all six stacked
would look broken, not simplified; `head1` specifically is the same
default the real engine itself uses (`Object::setHeadIndex(1)`, confirmed
at `engines/twp/motor.cpp:555`/`object.cpp:550`), not a guess. Every
other layer (`eyes_left`/`eyes_right`/`blink`/both hats) is an optional
overlay or alternation, so left out of the *composited* preview — they
still show up in the layer list below, just not stacked into one
character. Compositing the general case (head-swapping, hats,
lip-syncing to a `blink`/`eyes_*` layer) is real, separate work.

**Playback is one shared frame counter, not truly per-layer.** Different
layers can have different frame counts (a `body` walk cycle might have 9
frames, a `head1` alternative just 1) — advancing one counter and
wrapping each layer's own frame list independently (`modBy (length of
its own frames)`) keeps everything synchronized without needing a
separate clock per layer. The rate itself comes from the picked
animation's own `fps` when set, else a default — real per-*layer* `fps`
overrides (`Engine.Animation.Layer.fps`, genuinely present on some real
layers) are **not** respected yet, a deliberate simplification, not an
oversight.
-}

import Browser
import Browser.Events
import Codec
import Engine.Animation as Animation exposing (Animation, Content(..), Layer)
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import File exposing (File)
import Html exposing (Html, div, option, optgroup, select, text)
import Html.Attributes exposing (attribute, checked, selected, style, type_, value)
import Html.Events exposing (onCheck, onClick, onInput, preventDefaultOn)
import Http
import Json.Decode as Decode
import List.Extra
import Phosphor
import Task
import Time


{-| The animation picked on load, before the user touches the picker.
-}
defaultAnimationName : String
defaultAnimationName =
    "stand_front"


{-| The two layers rendered in the *composited* preview — see this
module's own doc for why.
-}
bodyLayerName : String
bodyLayerName =
    "body"


defaultHeadLayerName : String
defaultHeadLayerName =
    "head1"


{-| The zoom levels offered in the picker, and which one is selected on
load — Delores's own sprites are tiny (a `64×100` canvas for
`stand_front`), too small to inspect at native size, so 100% isn't the
default. `zoom` (the picked factor) is applied to the composited
character exactly the way the old hardcoded `displayScale` constant used
to be: one CSS `transform: scale(...)` on the whole composited stack, so
every layer's real `frame`/`offset` values stay in plain, native pixel
units and nothing needs multiplying by hand.
-}
zoomLevels : List Float
zoomLevels =
    [ 0.5, 1, 2, 4 ]


defaultZoom : Float
defaultZoom =
    2


{-| Every per-frame thumbnail in the layer list is this size on screen,
regardless of the real frame's own (varying) native size — see
`viewThumbnail`'s own doc for how that's done without distorting it.
-}
thumbnailSize : Float
thumbnailSize =
    32


{-| Playback rate when the picked animation itself doesn't set `fps`:
TWP's `DEFAULT_FPS`, as in the game (`Engine.Actor`). See this module's
own doc for why per-layer `fps` isn't respected yet either.
-}
defaultFps : Float
defaultFps =
    10


main : Program (Maybe String) Model Msg
main =
    Browser.element
        { init = init
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


{-| Remembers the last successfully-loaded animation rig's own file
name (e.g. `"DeloresAnimation.json"`) in `localStorage`, keyed on the
host page's own JS -- see `animation-studio.html`, and `SceneStudio`'s
own `saveLastSceneFileName` (this tool's port mirrors it exactly, down
to the reasoning: only the *name* is persisted, looked up fresh under
`Animation/` on the next startup, not an arbitrary dropped file from
elsewhere on disk).
-}
port saveLastAnimationFileName : String -> Cmd msg


{-| `NotLoaded` is the real startup state now -- this tool no longer
fetches a fixed rig on its own: it waits for an animation JSON to be
dropped onto it, and only then kicks off `Loading` the corresponding
spritesheet over `Http`, resolved from the dropped rig's own `sheet`
field (see `Engine.Animation`'s own doc -- denormalized onto every
`Animation`, the same way `Engine.Scene.Scene.sheet` works).
-}
type Load a
    = NotLoaded
    | Loading
    | Loaded a
    | Failed String


type alias Model =
    { rig : Load (List Animation)
    , spriteSheet : Load SpriteSheet
    , selectedAnimationName : String
    , frameIndex : Int
    , playing : Bool
    , looping : Bool
    , zoom : Float
    , isDraggingOver : Bool
    }


type Msg
    = GotSpriteSheet (Result Http.Error SpriteSheet)
    | PickedAnimation String
    | PickedZoom Float
    | ClickedPlayStop
    | ToggledLoop Bool
    | PickedFrame Int
    | Tick
    | DroppedAnimationFile File
    | GotDroppedAnimationFileContent String String
    | DragEnteredDropZone
    | DragLeftDropZone
    | GotRememberedRig (Result Http.Error (List Animation))


{-| `flags` is whatever `animation-studio.html`'s own bootstrap script
read out of `localStorage` before starting the Elm app -- the last
animation rig file name saved by `saveLastAnimationFileName`, or
`Nothing` if there isn't one yet. When present, it names a file under
`Animation/`, fetched over `Http` exactly the way this tool used to
always fetch `DeloresAnimation.json`; any failure there (missing/
renamed file, bad JSON) just falls back to the ordinary blank slate
rather than showing an error the user never asked to see -- this is an
automatic background retry of what they had open last time, not
something they triggered themselves.
-}
init : Maybe String -> ( Model, Cmd Msg )
init lastAnimationFileName =
    let
        model : Model
        model =
            { rig = NotLoaded
            , spriteSheet = NotLoaded
            , selectedAnimationName = defaultAnimationName
            , frameIndex = 0
            , playing = False
            , looping = False
            , zoom = defaultZoom
            , isDraggingOver = False
            }
    in
    case lastAnimationFileName of
        Just fileName ->
            ( { model | rig = Loading }
            , Http.get
                { url = "./Game/Animation/" ++ fileName
                , expect = Http.expectJson GotRememberedRig (Codec.decoder Animation.codec)
                }
            )

        Nothing ->
            ( model, Cmd.none )


{-| Fetches the spritesheet a *decoded* rig names via its own `sheet`
field (denormalized onto every `Animation`, so the first one in the
list carries it same as any other) -- the same URL shape `init` used
to build for the one fixed rig it loaded, just triggered once a rig is
actually known instead of unconditionally at startup.
-}
fetchSpriteSheetCmd : List Animation -> Cmd Msg
fetchSpriteSheetCmd animations =
    let
        sheetName : String
        sheetName =
            animations |> List.head |> Maybe.map .sheet |> Maybe.withDefault ""
    in
    Http.get
        { url = "./Game/SpriteSheets/" ++ sheetName ++ ".json"
        , expect = Http.expectJson GotSpriteSheet (Codec.decoder SpriteSheet.codec)
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        DroppedAnimationFile file ->
            ( { model | isDraggingOver = False }
            , Task.perform (GotDroppedAnimationFileContent (File.name file)) (File.toString file)
            )

        GotDroppedAnimationFileContent fileName raw ->
            case Codec.decodeString Animation.codec raw of
                Ok animations ->
                    -- A drop replaces whatever was loaded before -- reset
                    -- playback state so nothing from the old rig lingers,
                    -- but leave `zoom`/`looping` alone: those are display
                    -- preferences, not per-document data (unlike
                    -- `SceneStudio`'s `zoom`, which resets to the new
                    -- scene's own native `pixelScale` because there *is*
                    -- no equivalent per-rig default here).
                    ( { model
                        | rig = Loaded animations
                        , spriteSheet = Loading
                        , selectedAnimationName = defaultAnimationName
                        , frameIndex = 0
                        , playing = False
                      }
                    , Cmd.batch [ fetchSpriteSheetCmd animations, saveLastAnimationFileName fileName ]
                    )

                Err error ->
                    ( { model | rig = Failed (Decode.errorToString error), spriteSheet = NotLoaded }
                    , Cmd.none
                    )

        DragEnteredDropZone ->
            ( { model | isDraggingOver = True }, Cmd.none )

        DragLeftDropZone ->
            ( { model | isDraggingOver = False }, Cmd.none )

        GotRememberedRig (Ok animations) ->
            ( { model | rig = Loaded animations, spriteSheet = Loading }
            , fetchSpriteSheetCmd animations
            )

        GotRememberedRig (Err _) ->
            -- The remembered file is gone, renamed, or no longer valid --
            -- this was an automatic background retry, not something the
            -- user asked for, so it fails quietly into the ordinary blank
            -- slate rather than showing an error for a load they never
            -- triggered themselves.
            ( { model | rig = NotLoaded }, Cmd.none )

        GotSpriteSheet (Ok sheet) ->
            ( { model | spriteSheet = Loaded sheet }, Cmd.none )

        GotSpriteSheet (Err err) ->
            ( { model | spriteSheet = Failed (httpErrorToString err) }, Cmd.none )

        PickedAnimation name ->
            ( { model | selectedAnimationName = name, frameIndex = 0 }, Cmd.none )

        PickedZoom zoom ->
            ( { model | zoom = zoom }, Cmd.none )

        ClickedPlayStop ->
            ( { model | playing = not model.playing }, Cmd.none )

        ToggledLoop looping ->
            ( { model | looping = looping }, Cmd.none )

        PickedFrame index ->
            ( { model | frameIndex = index }, Cmd.none )

        Tick ->
            case selectedAnimation model of
                Nothing ->
                    ( model, Cmd.none )

                Just animation ->
                    let
                        nextIndex : Int
                        nextIndex =
                            model.frameIndex + 1
                    in
                    if not model.looping && nextIndex >= longestLayerFrameCount animation then
                        -- Reached the end of the longest layer's frames with
                        -- looping off — stop right there, holding on the
                        -- last frame, instead of wrapping back to the start.
                        ( { model | playing = False }, Cmd.none )

                    else
                        ( { model | frameIndex = nextIndex }, Cmd.none )


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        [ if model.playing then
            case ( model.rig, selectedAnimation model ) of
                ( Loaded _, Just animation ) ->
                    Time.every (1000 / animationFps animation) (\_ -> Tick)

                _ ->
                    Sub.none

          else
            Sub.none
        , Browser.Events.onKeyDown playStopShortcutDecoder
        ]


{-| Spacebar toggles Play/Stop, the conventional shortcut for this kind
of control (media players etc.) -- guarded so it doesn't fire when an
`<input>`/`<select>`/`<button>` already has keyboard focus, since space
is *also* each of those elements' own native "activate me" key.
Without the guard: pressing space to tick the Loop checkbox would
silently *also* toggle playback, and pressing space right after
clicking the Play/Stop button itself (which focuses it) would
double-toggle -- once from the browser's own native
space-activates-the-focused-button behavior, once again from this
global shortcut.
-}
playStopShortcutDecoder : Decode.Decoder Msg
playStopShortcutDecoder =
    Decode.map2 Tuple.pair
        (Decode.field "code" Decode.string)
        (Decode.at [ "target", "tagName" ] Decode.string)
        |> Decode.andThen
            (\( code, targetTagName ) ->
                if code == "Space" && not (List.member targetTagName [ "INPUT", "SELECT", "BUTTON" ]) then
                    Decode.succeed ClickedPlayStop

                else
                    Decode.fail "not the global play/stop shortcut"
            )


selectedAnimation : Model -> Maybe Animation
selectedAnimation model =
    case model.rig of
        Loaded animations ->
            findAnimation model.selectedAnimationName animations

        _ ->
            Nothing


findAnimation : String -> List Animation -> Maybe Animation
findAnimation name animations =
    animations |> List.filter (\a -> a.name == name) |> List.head


animationFps : Animation -> Float
animationFps animation =
    animation.fps |> Maybe.map toFloat |> Maybe.withDefault defaultFps


httpErrorToString : Http.Error -> String
httpErrorToString error =
    case error of
        Http.BadUrl url ->
            "Bad URL: " ++ url

        Http.Timeout ->
            "The request timed out"

        Http.NetworkError ->
            "Network error -- is this being served over http (npm run animation), not opened as a file?"

        Http.BadStatus code ->
            "Server responded with status " ++ String.fromInt code

        Http.BadBody message ->
            "Couldn't decode the response: " ++ message



-- VIEW


view : Model -> Html Msg
view model =
    div
        [ style "font-family" "-apple-system, sans-serif"
        , style "display" "flex"
        , style "flex-direction" "column"
        , style "height" "100vh"

        -- Drop works anytime, not just on the empty-state screen -- see
        -- `SceneStudio`'s own doc for the identical reasoning. `dragover`
        -- must call `preventDefault` or the browser refuses to fire
        -- `drop` at all; reusing `DragEnteredDropZone` for that also
        -- keeps the hover highlight in sync with what's actually a valid
        -- drop target.
        , preventDefaultOn "dragover" (Decode.succeed ( DragEnteredDropZone, True ))
        , preventDefaultOn "dragleave" (Decode.succeed ( DragLeftDropZone, True ))
        , preventDefaultOn "drop" (Decode.map (\msg -> ( msg, True )) animationFileDecoder)
        ]
        (case ( model.rig, model.spriteSheet ) of
            ( Loaded _, Loaded _ ) ->
                viewLoadedLayout model

            ( Failed err, _ ) ->
                [ viewEmptyState model.isDraggingOver (viewErrorMessage ("Couldn't load the animation rig: " ++ err)) ]

            ( _, Failed err ) ->
                [ viewEmptyState model.isDraggingOver (viewErrorMessage ("Couldn't load the sprite sheet: " ++ err)) ]

            ( NotLoaded, _ ) ->
                [ viewEmptyState model.isDraggingOver (viewMessage "No animation loaded. Drop an animation JSON file here") ]

            _ ->
                [ viewEmptyState model.isDraggingOver (viewMessage "Loading…") ]
        )


{-| The standard `elm/file` drag-and-drop shape, straight from its own
package doc -- see `SceneStudio`'s own `sceneFileDecoder`, the identical
pattern. The dropped file's raw text content is read asynchronously
afterward, in `update`'s own `DroppedAnimationFile` handling
(`File.toString`), not here.
-}
animationFileDecoder : Decode.Decoder Msg
animationFileDecoder =
    Decode.at [ "dataTransfer", "files" ] (Decode.index 0 File.decoder)
        |> Decode.map DroppedAnimationFile


{-| Today's toolbar+stage+info+layer-list layout -- only reachable once
both `rig` and `spriteSheet` are `Loaded` (see `view`'s own `case`),
same markup as before this module accepted drops at all.
-}
viewLoadedLayout : Model -> List (Html Msg)
viewLoadedLayout model =
    [ viewToolbar model
    , div
        [ style "flex" "1"
        , style "display" "flex"
        , style "flex-direction" "column"
        , style "min-height" "0"
        ]
        [ viewStageArea model
        , viewAnimationInfo model
        , viewLayerListArea model
        ]
    ]


{-| The whole app while there's no fully-loaded rig+spritesheet yet
(startup, a decode/fetch error, or a fetch in flight) -- no toolbar
(nothing to pick/play yet), no layer list, just a centered message
filling the same space the toolbar+stage column normally would.
Highlighted (a lighter background + a dashed border) while
`isDraggingOver`, confirming the drop target is "live" before the file
is released -- see `SceneStudio`'s own `viewEmptyState`, the identical
pattern.
-}
viewEmptyState : Bool -> Html Msg -> Html Msg
viewEmptyState isDraggingOver messageView =
    div
        [ style "flex" "1"
        , style "display" "flex"
        , style "align-items" "center"
        , style "justify-content" "center"
        , style "box-sizing" "border-box"
        , style "border" "2px dashed"
        , style "border-color"
            (if isDraggingOver then
                "#888"

             else
                "transparent"
            )
        , style "background"
            (if isDraggingOver then
                "#333"

             else
                "#2b2b2b"
            )
        ]
        [ div
            [ style "display" "flex"
            , style "flex-direction" "column"
            , style "align-items" "center"
            , style "gap" "2rem"
            ]
            [ Phosphor.boxArrowDown Phosphor.Light
                |> Phosphor.withSize 6
                |> Phosphor.withSizeUnit "rem"
                |> Phosphor.toHtml [ style "color" "#eee" ]
            , messageView
            ]
        ]


viewToolbar : Model -> Html Msg
viewToolbar model =
    div
        [ style "display" "flex"
        , style "align-items" "center"
        , style "justify-content" "space-between"
        , style "padding" "0.625rem 1rem"
        , style "border-bottom" "1px solid #ccc"
        , style "font-size" "var(--text-sm)"
        ]
        [ div [ style "display" "flex", style "align-items" "center", style "gap" "0.5rem" ]
            [ text ("Animation: " ++ model.selectedAnimationName)
            , viewAnimationPicker model
            , Html.label
                [ style "display" "flex"
                , style "align-items" "center"
                , style "gap" "0.25rem"
                , style "font-size" "var(--text-base)"
                ]
                [ Phosphor.magnifyingGlassPlus Phosphor.Regular |> Phosphor.toHtml []
                , text "Zoom "
                , viewZoomPicker model
                ]
            ]
        , div [ style "display" "flex", style "align-items" "center", style "gap" "0.75rem" ]
            [ Html.label
                [ style "display" "flex"
                , style "align-items" "center"
                , style "gap" "0.25rem"
                , style "font-size" "var(--text-base)"
                ]
                [ Html.input [ type_ "checkbox", checked model.looping, onCheck ToggledLoop ] []
                , Phosphor.repeat Phosphor.Regular |> Phosphor.toHtml []
                , text "Loop"
                ]
            , Html.button
                [ onClick ClickedPlayStop
                , style "display" "flex"
                , style "align-items" "center"
                , style "gap" "0.375rem"
                , style "padding" "0.5rem"
                , style "font-size" "var(--text-base)"
                , style "border" "1px solid #ccc"
                , style "border-radius" "0.25rem"
                , style "background" "white"
                ]
                (if model.playing then
                    [ Phosphor.stop Phosphor.Regular |> Phosphor.toHtml [], text "Stop" ]

                 else
                    [ Phosphor.play Phosphor.Regular |> Phosphor.toHtml [], text "Play" ]
                )
            ]
        ]


viewAnimationPicker : Model -> Html Msg
viewAnimationPicker model =
    case model.rig of
        Loaded animations ->
            select
                [ onInput PickedAnimation
                , style "font-size" "var(--text-base)"
                , style "padding" "0.5rem"
                , style "border" "1px solid #ccc"
                , style "border-radius" "0.25rem"
                , style "background" "white"
                ]
                (animations
                    |> List.map .name
                    |> groupAnimationNames
                    |> List.map (viewAnimationEntry model.selectedAnimationName)
                )

        NotLoaded ->
            text ""

        Loading ->
            text "Loading animations…"

        Failed err ->
            text ("Couldn't load animations: " ++ err)


{-| One entry in the (possibly grouped) animation picker -- either a
lone animation with no siblings sharing its `animationGroupKey`, shown
as a plain top-level `<option>`, or 2+ animations that do share one,
shown as one `<optgroup>`.
-}
type AnimationEntry
    = SingleAnimation String
    | AnimationGroup String (List String)


{-| The rig's 101 real animation names are too flat a list to scan
(confirmed against `Animation/DeloresAnimation.json`) -- but they do
follow a real naming convention: an action word, then qualifiers, then
often a direction (`front`/`back`/`right`). Grouping by each name's
first `_`-delimited token recovers that structure cheaply and, checked
against the real data, groups 92 of the 101 names into 19 sensible
`<optgroup>`s (the biggest, `"take"`, holds all 36 `take_photo_*`
shot/pose variants; the example from the request, `takeoff_foil_hat_*`,
lands in its own 2-member `"takeoff"` group alongside
`takeoff_pirate_hat_front`) -- leaving only 6 genuinely one-off
animations (`kick_back`, `excited_front`, ...) ungrouped. A group only
forms for 2+ names sharing a token; a lone one stays a plain option
instead of a single-item group, which would just be visual noise.
-}
groupAnimationNames : List String -> List AnimationEntry
groupAnimationNames names =
    names
        |> List.sort
        |> List.Extra.gatherEqualsBy animationGroupKey
        |> List.map
            (\( name, rest ) ->
                case rest of
                    [] ->
                        SingleAnimation name

                    _ ->
                        AnimationGroup (animationGroupKey name) (name :: rest)
            )
        |> List.sortBy animationEntryKey


animationGroupKey : String -> String
animationGroupKey name =
    name |> String.split "_" |> List.head |> Maybe.withDefault name


animationEntryKey : AnimationEntry -> String
animationEntryKey entry =
    case entry of
        SingleAnimation name ->
            name

        AnimationGroup key _ ->
            key


viewAnimationEntry : String -> AnimationEntry -> Html Msg
viewAnimationEntry selectedName entry =
    case entry of
        SingleAnimation name ->
            viewAnimationOption selectedName name

        AnimationGroup key names ->
            optgroup [ attribute "label" key ] (List.map (viewAnimationOption selectedName) names)


viewAnimationOption : String -> String -> Html Msg
viewAnimationOption selectedName name =
    option [ value name, selected (name == selectedName) ] [ text name ]


{-| The value of each `<option>` is the zoom factor itself, formatted as
a plain float string (e.g. `"2"`) -- parsed back with `String.toFloat` on
`onInput`, defaulting to the current zoom in the (should-never-happen)
case a value doesn't parse, since every option here comes from
`zoomLevels` itself.
-}
viewZoomPicker : Model -> Html Msg
viewZoomPicker model =
    select
        [ onInput (\raw -> PickedZoom (String.toFloat raw |> Maybe.withDefault model.zoom))
        , style "font-size" "var(--text-base)"
        , style "padding" "0.5rem"
        , style "border" "1px solid #ccc"
        , style "border-radius" "0.25rem"
        , style "background" "white"
        ]
        (zoomLevels
            |> List.map
                (\zoom ->
                    option
                        [ value (String.fromFloat zoom), selected (zoom == model.zoom) ]
                        [ text (String.fromInt (round (zoom * 100)) ++ "%") ]
                )
        )


viewStageArea : Model -> Html Msg
viewStageArea model =
    div
        [ style "flex" "0 0 320px"
        , style "display" "flex"
        , style "align-items" "center"
        , style "justify-content" "center"
        , style "background" "#2b2b2b"
        ]
        [ viewStage model ]


viewStage : Model -> Html Msg
viewStage model =
    case ( model.rig, model.spriteSheet ) of
        ( Failed err, _ ) ->
            viewMessage ("Couldn't load the animation rig: " ++ err)

        ( _, Failed err ) ->
            viewMessage ("Couldn't load the sprite sheet: " ++ err)

        ( Loaded _, Loaded sheet ) ->
            case selectedAnimation model of
                Just animation ->
                    viewCharacter sheet animation model.frameIndex model.zoom

                Nothing ->
                    viewMessage ("Animation \"" ++ model.selectedAnimationName ++ "\" wasn't found in the loaded rig")

        _ ->
            viewMessage "Loading…"


viewMessage : String -> Html msg
viewMessage message =
    div [ style "color" "#eee", style "font-size" "var(--text-lg)" ] [ text message ]


{-| Same as `viewMessage`, but red -- for a failed JSON drop or a failed
network request (see `view`'s own `Failed` branches), so an actual
error reads differently at a glance from the blank-slate/"Loading…"
copy `viewMessage` is otherwise used for.
-}
viewErrorMessage : String -> Html msg
viewErrorMessage message =
    div [ style "color" "#f66", style "font-size" "var(--text-lg)" ] [ text message ]


{-| Composites `bodyLayerName`/`defaultHeadLayerName`'s current frame
into one on-screen character — see this module's own doc for why just
these two layers, and why overlaying them at a shared origin is correct.
-}
viewCharacter : SpriteSheet -> Animation -> Int -> Float -> Html msg
viewCharacter sheet animation frameIndex zoom =
    let
        layerGeometry : String -> Maybe FrameGeometry
        layerGeometry layerName =
            layersOf animation
                |> List.filter (\layer -> layer.name == layerName)
                |> List.head
                |> Maybe.andThen (currentFrameName frameIndex)
                |> Maybe.andThen (\frameName -> SpriteSheet.frame frameName sheet)
    in
    case layerGeometry bodyLayerName of
        Nothing ->
            viewMessage
                ("No \"" ++ bodyLayerName ++ "\" layer with a resolvable frame found for \"" ++ animation.name ++ "\"")

        Just bodyGeometry ->
            let
                layers : List FrameGeometry
                layers =
                    bodyGeometry
                        :: (layerGeometry defaultHeadLayerName
                                |> Maybe.map List.singleton
                                |> Maybe.withDefault []
                           )
            in
            div
                -- `transform` doesn't affect layout/box size, only how it
                -- paints -- so the actual on-screen (scaled) footprint has
                -- to be given explicitly here, on an outer wrapper, or a
                -- flex/grid parent centers the tiny *unscaled* box instead
                -- and the visible, scaled result ends up looking
                -- off-center (confirmed: exactly what happened before this
                -- wrapper existed).
                [ style "width" (px (bodyGeometry.sourceSize.x * zoom))
                , style "height" (px (bodyGeometry.sourceSize.y * zoom))
                , style "border" "4px solid lightgray"
                ]
                [ div
                    [ style "position" "relative"
                    , style "width" (px bodyGeometry.sourceSize.x)
                    , style "height" (px bodyGeometry.sourceSize.y)
                    , style "transform" ("scale(" ++ String.fromFloat zoom ++ ")")
                    , style "transform-origin" "top left"
                    , style "image-rendering" "pixelated"
                    ]
                    (List.map (viewLayer ("./Game/SpriteSheets/" ++ sheet.image)) layers)
                ]


{-| The frame name a layer is currently showing — `frameIndex` wraps
around that *specific* layer's own frame count (see this module's own
doc for why one shared counter still works with mismatched lengths).
`Nothing` for a layer with no frames at all.
-}
currentFrameName : Int -> Layer -> Maybe String
currentFrameName frameIndex layer =
    case layer.frames of
        [] ->
            Nothing

        frames ->
            frames |> List.drop (modBy (List.length frames) frameIndex) |> List.head


{-| One layer's current frame, cropped from the atlas image via plain CSS
`background-position` (no canvas, no WebGL) — positioned at `offset`
inside the shared canvas `viewCharacter` already sized to `sourceSize`,
so a trimmed frame lands exactly where it should relative to its
siblings rather than snapping to `(0,0)`.
-}
viewLayer : String -> FrameGeometry -> Html msg
viewLayer imageUrl geometry =
    div
        [ style "position" "absolute"
        , style "left" (px geometry.offset.x)
        , style "top" (px geometry.offset.y)
        , style "width" (px geometry.frame.width)
        , style "height" (px geometry.frame.height)
        , style "background-image" ("url(\"" ++ imageUrl ++ "\")")
        , style "background-repeat" "no-repeat"
        , style "background-position" (px -geometry.frame.x ++ " " ++ px -geometry.frame.y)
        ]
        []


{-| One line of at-a-glance facts about the picked animation, right above
the layer list: its own `fps` (only shown when the data actually sets
one — this is about what the animation *declares*, not what `animationFps`
falls back to for playback), and `longestLayerFrameCount`.
-}
viewAnimationInfo : Model -> Html msg
viewAnimationInfo model =
    case selectedAnimation model of
        Nothing ->
            text ""

        Just animation ->
            div
                [ style "padding" "0.5rem 1rem"
                , style "font-size" "var(--text-base)"
                , style "text-align" "left"
                , style "color" "#ccc"
                , style "background" "#252525"
                , style "border-bottom" "1px solid #333"
                ]
                [ text (animationInfoText animation) ]


animationInfoText : Animation -> String
animationInfoText animation =
    let
        fpsText : Maybe String
        fpsText =
            animation.fps |> Maybe.map (\fps -> String.fromInt fps ++ " fps")
    in
    [ fpsText, Just (String.fromInt (longestLayerFrameCount animation) ++ " frames (longest layer)") ]
        |> List.filterMap identity
        |> String.join "  ·  "


{-| How many frames the *longest* layer of an animation has — not every
layer's own count, since layers commonly differ (see this module's own
doc on shared-counter playback), but the longest one is what determines
how long a full, non-looping play-through actually takes (see `Tick`'s
own handling of `looping`).
-}
longestLayerFrameCount : Animation -> Int
longestLayerFrameCount animation =
    layersOf animation
        |> List.map (.frames >> List.length)
        |> List.maximum
        |> Maybe.withDefault 0



{-| The layers this studio shows: a `Layers` animation's own, none for a
`Frames` one (a costume's few flat animations, e.g. in
`DeloresDancingAnimation`) -- this studio only previews rigs.
-}
layersOf : Animation -> List Layer
layersOf animation =
    case animation.content of
        Layers layers ->
            layers

        Frames _ ->
            []



-- LAYER LIST


viewLayerListArea : Model -> Html Msg
viewLayerListArea model =
    div
        [ style "flex" "1"
        , style "overflow-y" "auto"
        , style "background" "#1e1e1e"
        ]
        [ case ( model.spriteSheet, selectedAnimation model ) of
            ( Loaded sheet, Just animation ) ->
                div [] (List.map (viewLayerRow sheet model.frameIndex) (layersOf animation))

            _ ->
                text ""
        ]


viewLayerRow : SpriteSheet -> Int -> Layer -> Html Msg
viewLayerRow sheet frameIndex layer =
    div
        [ style "display" "flex"
        , style "align-items" "center"
        , style "gap" "0.5rem"
        , style "padding" "0.375rem 0.75rem"
        , style "border-bottom" "1px solid #333"
        ]
        [ div
            [ style "width" "90px"
            , style "flex" "0 0 90px"
            , style "color" "#ddd"
            , style "font-size" "var(--text-sm)"
            , style "white-space" "nowrap"
            , style "overflow" "hidden"
            , style "text-overflow" "ellipsis"
            ]
            [ text layer.name ]
        , div
            [ style "display" "flex"
            , style "gap" "0.25rem"
            , style "overflow-x" "auto"
            ]
            (layer.frames
                |> List.indexedMap
                    (\index frameName ->
                        viewThumbnail sheet (index == modBy (List.length layer.frames) frameIndex) index frameName
                    )
            )
        ]


{-| One frame's thumbnail, always `thumbnailSize`-square on screen
regardless of the real frame's own (varying) native size. Unlike
`viewLayer`, this ignores `offset`/`sourceSize` entirely — a thumbnail's
job is "what does this frame look like," not "where does it align to
its siblings" — and scales from its own *center* (CSS's own default
`transform-origin`), not `viewCharacter`'s "top left", since here the
one frame being shown is already centered by the flex row around it;
centered scaling keeps it centered, corner-scaling wouldn't.

A real `<button>` (not a `div` with an `onClick`), so it's keyboard-
reachable and clicking it is a real interaction, not just a visual
affordance — clicking jumps the shared `frameIndex` straight to this
frame's own index, so the next `Play` press continues from exactly
there. The button's native chrome (background/border/font) is reset via
inline styles the same way every other element here is styled, so it
looks identical to the plain `div` this used to be.
-}
viewThumbnail : SpriteSheet -> Bool -> Int -> String -> Html Msg
viewThumbnail sheet isCurrent index frameName =
    Html.button
        [ onClick (PickedFrame index)
        , style "flex" ("0 0 " ++ px thumbnailSize)
        , style "width" (px thumbnailSize)
        , style "height" (px thumbnailSize)
        , style "display" "flex"
        , style "align-items" "center"
        , style "justify-content" "center"
        , style "overflow" "hidden"
        , style "background" "#111"
        , style "padding" "0"
        , style "margin" "0"
        , style "font" "inherit"
        , style "color" "inherit"
        , style "cursor" "pointer"
        , style "border"
            (if isCurrent then
                "2px solid #4af"

             else
                "1px solid #333"
            )
        ]
        [ case SpriteSheet.frame frameName sheet of
            Nothing ->
                text ""

            Just geometry ->
                let
                    scale =
                        min (thumbnailSize / geometry.frame.width) (thumbnailSize / geometry.frame.height)
                in
                div
                    [ style "width" (px geometry.frame.width)
                    , style "height" (px geometry.frame.height)
                    , style "transform" ("scale(" ++ String.fromFloat scale ++ ")")
                    , style "background-image" ("url(\"./Game/SpriteSheets/" ++ sheet.image ++ "\")")
                    , style "background-repeat" "no-repeat"
                    , style "background-position" (px -geometry.frame.x ++ " " ++ px -geometry.frame.y)
                    , style "image-rendering" "pixelated"
                    ]
                    []
        ]


px : Float -> String
px value =
    String.fromFloat value ++ "px"
