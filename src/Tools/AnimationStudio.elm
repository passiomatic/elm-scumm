module Tools.AnimationStudio exposing (main)

{-| A small standalone viewer for DeloresDev's real animation assets —
separate from the actual game (`Main.elm`), the same way `ZakRunner` is.
Loads the real `Animation/DeloresAnimation.json` rig and the real
`SpriteSheets/Delores.json` atlas over HTTP, and renders one hardcoded
animation's first frame using CSS alone (`background-position` cropping
a `<div>` against the real `SpriteSheets/Delores.png`) — no WebGL, no
`elm-canvas`, deliberately, to see whether CSS clipping is good enough on
its own before reaching for either.

Needs an HTTP origin, not `file://` — unlike `ZakRunner` (pure `elm make
→ open html`, no I/O at all), this fetches real files, so run it via the
same dev server `Main.elm` already uses:

    npm run dev

then open `animation-studio.html` at whatever origin `elm-watch` prints
(it picks a free port each run, so there's no fixed URL to hardcode here).

**Scoped deliberately narrow for this first pass** — no animation picker
(`design/Engine Implementation.md`'s "Open points" territory, not this
tool's job yet), no frame-by-frame playback, no timeline/layer-lanes
panel (all explicitly later work). Hardcodes `"stand_front"`, a real,
static idle pose (confirmed: every one of its 12 layers has exactly one
frame — nothing to animate yet either, which is fine, since proving CSS
cropping against real trimmed art is the actual goal here, not motion).

**Renders only two of `stand_front`'s 12 layers: `body` and `head1`.**
Not an arbitrary trim — `head1`..`head6` are mutually-exclusive lip-sync
mouth-shape alternatives (confirmed against the real `engines/twp`
source, see `Engine.Animation`'s own doc), so showing all six stacked
would look broken, not simplified. `head1` specifically is the same
default the real engine itself uses (`Object::setHeadIndex(1)`, confirmed
at `engines/twp/motor.cpp:555`/`object.cpp:550`), not a guess. Every
other layer (`eyes_left`/`eyes_right`/`blink`/both hats) is an optional
overlay or alternation, not part of a base standing pose, so left out
entirely for now. Confirmed `body`/`head1` share the exact same
`sourceSize` (`64×100`) in the real atlas — real evidence the two are
authored against one shared per-character canvas, which is what makes
overlaying them at a common origin correct rather than a lucky guess.
Compositing the general case (arbitrary layers, head-swapping, hats) is
real, separate work for later, alongside the layer-lanes timeline it
naturally belongs with.
-}

import Browser
import Codec
import Engine.Animation as Animation exposing (Animation)
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import Html exposing (Html, div, text)
import Html.Attributes exposing (style)
import Http


{-| The one animation this first pass hardcodes — see this module's own
doc for why `"stand_front"` and not a picker.
-}
defaultAnimationName : String
defaultAnimationName =
    "stand_front"


{-| The two layers rendered for now — see this module's own doc.
-}
bodyLayerName : String
bodyLayerName =
    "body"


defaultHeadLayerName : String
defaultHeadLayerName =
    "head1"


{-| How large to draw the composited character on screen, relative to its
real, native pixel size (Delores's own sprites are tiny — a `64×100`
canvas — too small to inspect at 1:1). Applied as one CSS `transform:
scale(...)` on the whole composited stack, not baked into each layer's
own coordinates, so every layer's real `frame`/`offset` values stay in
plain, native pixel units and nothing needs multiplying by hand.
-}
displayScale : Float
displayScale =
    6


main : Program () Model Msg
main =
    Browser.element
        { init = init
        , update = update
        , view = view
        , subscriptions = \_ -> Sub.none
        }


type Load a
    = Loading
    | Loaded a
    | Failed String


type alias Model =
    { animation : Load Animation
    , spriteSheet : Load SpriteSheet
    }


type Msg
    = GotAnimationRig (Result Http.Error (List Animation))
    | GotSpriteSheet (Result Http.Error SpriteSheet)


init : () -> ( Model, Cmd Msg )
init _ =
    ( { animation = Loading, spriteSheet = Loading }
    , Cmd.batch
        [ Http.get
            { url = "./Animation/DeloresAnimation.json"
            , expect = Http.expectJson GotAnimationRig (Codec.decoder Animation.codec)
            }
        , Http.get
            { url = "./SpriteSheets/Delores.json"
            , expect = Http.expectJson GotSpriteSheet (Codec.decoder SpriteSheet.codec)
            }
        ]
    )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotAnimationRig (Ok animations) ->
            ( { model | animation = fromResult (findAnimation defaultAnimationName animations) }, Cmd.none )

        GotAnimationRig (Err err) ->
            ( { model | animation = Failed (httpErrorToString err) }, Cmd.none )

        GotSpriteSheet (Ok sheet) ->
            ( { model | spriteSheet = Loaded sheet }, Cmd.none )

        GotSpriteSheet (Err err) ->
            ( { model | spriteSheet = Failed (httpErrorToString err) }, Cmd.none )


fromResult : Result String a -> Load a
fromResult result =
    case result of
        Ok value ->
            Loaded value

        Err message ->
            Failed message


findAnimation : String -> List Animation -> Result String Animation
findAnimation name animations =
    animations
        |> List.filter (\a -> a.name == name)
        |> List.head
        |> Result.fromMaybe ("Animation \"" ++ name ++ "\" wasn't found in the loaded rig")


httpErrorToString : Http.Error -> String
httpErrorToString error =
    case error of
        Http.BadUrl url ->
            "Bad URL: " ++ url

        Http.Timeout ->
            "The request timed out"

        Http.NetworkError ->
            "Network error -- is this being served over http (npm run dev), not opened as a file?"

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
        ]
        [ div
            [ style "padding" "12px 16px"
            , style "border-bottom" "1px solid #ccc"
            , style "font-size" "14px"
            , style "font-weight" "600"
            ]
            [ text ("Animation Studio — " ++ defaultAnimationName) ]
        , div
            [ style "flex" "1"
            , style "display" "flex"
            , style "align-items" "center"
            , style "justify-content" "center"
            , style "background" "#2b2b2b"
            , style "min-height" "0"
            ]
            [ viewStage model ]
        ]


viewStage : Model -> Html Msg
viewStage model =
    case ( model.animation, model.spriteSheet ) of
        ( Failed err, _ ) ->
            viewMessage ("Couldn't load the animation rig: " ++ err)

        ( _, Failed err ) ->
            viewMessage ("Couldn't load the sprite sheet: " ++ err)

        ( Loaded animation, Loaded sheet ) ->
            viewCharacter sheet animation

        _ ->
            viewMessage "Loading…"


viewMessage : String -> Html msg
viewMessage message =
    div [ style "color" "#eee", style "font-size" "14px" ] [ text message ]


{-| Composites `bodyLayerName`/`defaultHeadLayerName`'s current (first,
for now) frame into one on-screen character — see this module's own doc
for why just these two layers, and why overlaying them at a shared
origin is correct here specifically.
-}
viewCharacter : SpriteSheet -> Animation -> Html msg
viewCharacter sheet animation =
    let
        layerGeometry : String -> Maybe FrameGeometry
        layerGeometry layerName =
            animation.layers
                |> List.filter (\layer -> layer.name == layerName)
                |> List.head
                |> Maybe.andThen (.frames >> List.head)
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
                [ style "width" (px (bodyGeometry.sourceSize.x * displayScale))
                , style "height" (px (bodyGeometry.sourceSize.y * displayScale))
                ]
                [ div
                    [ style "position" "relative"
                    , style "width" (px bodyGeometry.sourceSize.x)
                    , style "height" (px bodyGeometry.sourceSize.y)
                    , style "transform" ("scale(" ++ String.fromFloat displayScale ++ ")")
                    , style "transform-origin" "top left"
                    , style "image-rendering" "pixelated"
                    ]
                    (List.map (viewLayer ("./SpriteSheets/" ++ sheet.image)) layers)
                ]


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


px : Float -> String
px value =
    String.fromFloat value ++ "px"
