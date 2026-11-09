port module Tools.SceneStudio exposing (main)

{-| A standalone editor for a `Scene` and its declared `objects` —
separate from the actual game (`Main.elm`), the same way `AnimationStudio`
is. Renders the scene's `background`, its parallax `layers`, and its
`objects`, plus its walkboxes on demand. Starts with nothing loaded and accepts
_any_ scene JSON dropped onto it (see `sceneFileDecoder`/
`viewEmptyState`) -- read via `elm/file`'s `File.toString`, decoded with
the same `Scene.codec` an `Http.get` used to (back when this tool only
ever loaded one fixed file). The dropped scene's own `sheet` field (a
bare name, e.g. `"AStreet"`) still resolves and fetches its spritesheet
over `Http` exactly as before, just triggered by the drop instead of at
startup. There is a zoom picker, though (`viewToolbar`/`viewZoomPicker`,
styled just like `AnimationStudio`'s own), once a scene's actually
loaded -- scene art renders at its own native `pixelScale` by default,
often too large to see the whole scene at once, so the picker lets you
zoom back out.

Edits are saved by downloading the scene ("Download scene",
`viewDownloadSceneButton`) and putting the file back in `Delores/Scenes/`.

Run via

    npm run scene

then open `scene-studio.html` at whatever origin `elm-watch` prints (it
picks a free port each run, so there's no fixed URL to hardcode here).

**Reuses `Engine.Scene`'s `Scene`/`codec` and `Engine.SpriteSheet`'s
`SpriteSheet`/`frame`/`FrameGeometry` directly, the same way
`AnimationStudio` reuses them for `Animation` playback** — a scene's
`background` and each `layers[].names` are just more named frames in the
scene's own atlas (confirmed: `"background"`, `"sky"`, `"hills"`,
`"foreground"`, `"near_foreground"` are all real frames in
`SpriteSheets/Bank.json`, the same atlas the scene's 44 objects' own
sprites live in) — so the exact same crop-via-`background-position`
technique already proved out for animation frames applies unchanged
here, with no new rendering primitive and no risk of the two tools'
geometry math drifting apart.

**The background is itself just another parallax layer, not a special
case** — confirmed against the real, related `engines/twp` reimplementation
(`engines/twp/room.cpp`, the scene-parsing function): it constructs a
`Layer` for `background` with `parallax = (1, 1)` and `zsort = 0` _before_
parsing the JSON's own `layers[]` array, then pushes every real layer
into that same list. That's exactly why `Bank.json`'s own 4 real layers
use `zOrder` `-2, -1, 1, 2` and never `0` — `0` is already taken, by the
background. This module models that the same way: `scene.background`
becomes a synthetic `LayerEntry` (`parallax = 1`, `zOrder = 0`) unified
into one list with `scene.layers` before rendering, rather than being
drawn through separate code.

**Each layer's on-screen position is `-cameraX * layer.parallax`,
confirmed against `engines/twp/scenegraph.cpp`'s `ParallaxNode::getTrsf`**
(`translate = -cameraPos * parallax`, per axis) — a layer with
`parallax = 1` moves in lockstep with the camera (the background always
does, since its own parallax is fixed at 1), one with `parallax < 1`
lags behind it (appears farther away), one with `parallax > 1` overtakes
it (appears closer). **There's no real camera yet** (no actor to follow,
no scene changes here) — `cameraX` is a fixed `0` for now, so
every layer renders at its own native, unshifted position; the
multiplication is still wired up for real so plugging in a moving
camera later is a one-line change, not a rewrite.

**A layer's frame is positioned at its own `offset`, measured from the
scene's own top-left origin — not centered, confirmed by the same
`scenegraph.cpp`** (`ParallaxNode::drawCore`, `x + frame.spriteSourceSize.left`
starting from `x = 0`): a layer's untrimmed source canvas anchors flush
to the scene's `(0, 0)`, the same as the background, so a layer wider
than `size` (all 4 real ones are — e.g. `near_foreground` is 732px
against a 624px scene) simply overflows past the scene's own bounds at
`cameraX = 0`, clipped by the scene stage's own `overflow: hidden`,
exactly like it would in the real engine once `cameraX` starts moving
and reveals the rest.

**A `background`/layer `name` can be _several_ frame names, tiled
left-to-right into one wider image — a real need, confirmed against
`Delores/AStreet.wimpy` itself, not a hypothetical.** `AStreet`'s own
`background` is `["background_left", "background_right"]`, and its
`foreground` layer is `["foreground_left", "foreground_right"]` too
(`Bank.json` never needed more than one frame per layer, but
`Engine.Scene.LayerEntry.names`/`Scene.background` are both `List
String` regardless, so this module doesn't special-case the
single-frame case at all). Each tile's _untrimmed_ canvas
(`sourceSize`) sits edge-to-edge with the next one — confirmed by real
numbers, not assumed: `background_left`'s `sourceSize.width` is `2000`,
`background_right`'s is `600`, summing to exactly `2600`,
`AStreet.wimpy`'s own `room_size.x`. So tile _N_'s canvas starts at the
sum of every earlier tile's own `sourceSize.width`; the trimmed frame
within each tile still sits at its own `offset`, exactly like the
single-tile case already worked.

`LayerEntry.parallax` is a 2D vector, as in TWP: CityHall's and
BookStore's layers set a vertical rate too. The studio's camera never
moves vertically, so only its `x` shows here.

**Objects are anchored at their sprite's _center_, not their top-left —
confirmed against `engines/twp/scenegraph.cpp`'s `Anim::drawCore`**:
`left = spriteSourceSize.left - sourceSize.x / 2`, `top =
spriteSourceSize.top - sourceSize.y / 2`, i.e. the object's _untrimmed_
canvas is centered on `position`, then the trimmed frame's own `offset`
shifts it from there — the same nested "canvas, then trim" shape
`viewParallaxLayer`/`viewFrame` already use, just anchored at the
canvas's center instead of its top-left. This also matches this
codebase's own real data, independent of the engine source: `wallClock`'s
`hotspot` (`position: {x: -14, y: -12}, width: 27, height: 25`, i.e.
roughly `-14..13` by `-12..13`, straddling zero on both axes) only makes
sense as "roughly centered on the object's own anchor" against its real
`32×32` sprite — not as an offset from a top-left- or bottom-anchored
point.

**Only `Default` and `Prop` objects actually render a sprite here.**
A `Trigger` is an invisible zone and a `Spot` just a place to send
actors to (see `Engine.Scene.ObjectKind`): a `Spot` has no `zOrder`
(needed to know _where_ in the stack to draw) and a `Trigger` no
animations, so gating on "has a `zOrder`" and "has a first frame to
show" already leaves both out, without needing to match on `kind`.

**Which animation, and which frame of it, for a static (non-playing)
preview like this**: the object's own _first_ `animations` entry, and
that animation's own _first_ frame — a deliberately simple "what does
this object look like at rest" default, not a simulation of Zak's own
runtime state (open/closed, lit/unlit, ...), which lives in the script
layer this tool doesn't load. An object with zero `animations` (13 of
the 44 real ones, e.g. `bankPainting`/`bankSign` — likely baked directly
into the `background` art itself, needing no separate sprite) simply
renders nothing extra here, correctly.

-}

import Accessibility.Tabs as Tabs
import AltMath.Vector2 as Vector2 exposing (Vec2)
import Browser
import Browser.Dom as Dom
import Codec
import Color exposing (Color)
import Color.Extra
import Engine.Animation exposing (Animation, Content(..))
import Engine.Direction as Direction exposing (Direction(..))
import Engine.Lighting exposing (Light)
import Engine.Rect as Rect exposing (Rect)
import Engine.Scene as Scene exposing (LayerEntry, ObjectEntry, ObjectKind(..), Scene)
import Engine.SpriteSheet as SpriteSheet exposing (FrameGeometry, SpriteSheet)
import Engine.Walkbox exposing (Walkbox)
import File exposing (File)
import File.Download
import Html exposing (Html, div, option, select, text)
import Html.Attributes exposing (checked, id, selected, style, type_, value)
import Html.Events exposing (on, onCheck, onInput, preventDefaultOn)
import Http
import Json.Decode as Decode
import List.Extra
import Manifest
import Phosphor
import Set exposing (Set)
import Svg
import Svg.Attributes as SvgAttr
import Task


defultHotspot : Rect
defultHotspot =
    Rect -20 -20 40 40


{-| No real camera yet — see this module's own doc for why this is a
fixed `0` rather than missing entirely.
-}
cameraX : Float
cameraX =
    0


{-| The scrollable scene stage's own DOM id -- needed to read/set its
scroll position via `Browser.Dom` (see `centerCameraCmd`).
-}
sceneViewportId : String
sceneViewportId =
    "scene-viewport"


{-| The _scaled_ scene content div's own DOM id (the one with `transform:
scale(zoom)`, nested inside `sceneViewportId`) -- needed to convert a
click's raw `clientX`/`clientY` into scene-space coordinates (see
`ClickedScene`'s own handling): `Browser.Dom.getElement`'s returned
rect is this element's actual on-screen position, already reflecting
both the current scroll offset and the CSS scale, so
`(clientX - element.x) / zoom` lands exactly in the same unscaled
scene-pixel space every object's own geometry is already expressed in.
-}
sceneStageId : String
sceneStageId =
    "scene-stage"


main : Program (Maybe String) Model Msg
main =
    Browser.element
        { init = init
        , update = update
        , view = view
        , subscriptions = subscriptions
        }


{-| Remembers the last successfully-loaded scene file's own name (e.g.
`"AStreet.json"`) in `localStorage`, keyed on the host page's own JS --
see `scene-studio.html`. This tool's first port: nothing else here
needed to reach outside the Elm runtime before. Only the _name_ is
persisted, not its content, because on the next startup that name is
looked up fresh under `Delores/` (see `init`'s own flags handling) --
this only ever remembers one of the checked-in scenes, not an
arbitrary dropped file from elsewhere on disk (a browser can't re-open
a path it was never given a persistent handle to).
-}
port saveLastSceneFileName : String -> Cmd msg


{-| `NotLoaded` is the real startup state now -- the tool no longer
fetches any fixed scene on its own (see this module's own doc): it
waits for a scene JSON to be dropped onto it, and only then kicks off
`Loading` the corresponding spritesheet over `Http`, same as before.
-}
type Load a
    = NotLoaded
    | Loading
    | Loaded a
    | Failed String


type alias Model =
    { scene : Load Scene
    , spriteSheet : Load SpriteSheet
    , zoom : Float
    , selectedObjectName : Maybe String
    , hiddenLayerZOrders : Set Int
    , ambientLightEnabled : Bool
    , lightsVisible : Bool
    , walkboxesVisible : Bool
    , autoCenterObjects : Bool
    , inspectorTab : InspectorTab
    , objectFilter : String
    , isDraggingOver : Bool
    , selectedSceneFile : Maybe File

    {- The loaded scene's file name (`AStreet.json`), what "Download scene"
       saves it as.
    -}
    , sceneFileName : Maybe String
    }


{-| The inspector's tabs: the selected object's fields, or the scene's
own (its lighting, walkboxes and layers).
-}
type InspectorTab
    = ObjectTab
    | SceneTab


type Msg
    = GotSpriteSheet (Result Http.Error SpriteSheet)
    | PickedZoom Float
    | CenteredCamera (Result Dom.Error ())
    | ClickedScene Float Float
    | GotSceneElement Float Float (Result Dom.Error Dom.Element)
    | ToggledLayerVisibility Int Bool
    | PickedObjectName String
    | AddObject
    | ChangedObjectFilter String
    | ChangedObjectId String
    | ChangedObjectKind String
    | ChangedZOrder String
    | ChangedAmbientLight String
    | ToggledAmbientLight Bool
    | ToggledLights Bool
    | ToggledWalkboxes Bool
    | ToggledAutoCenterObjects Bool
    | ClickedDownloadScene
    | PickedInspectorTab InspectorTab (Task.Task Dom.Error ())
    | FocusedInspectorTab (Result Dom.Error ())
    | ChangedUseDirection String
    | ChangedUsePositionX String
    | ChangedUsePositionY String
    | ChangedPositionX String
    | ChangedPositionY String
    | SelectedSceneFile File
    | UploadSelectedSceneFile
    | DroppedSceneFile File
    | GotDroppedSceneFileContent String String
    | DragEnteredDropZone
    | DragLeftDropZone
    | GotRememberedScene (Result Http.Error Scene)


{-| The fixed zoom options offered alongside the scene's own `pixelScale`
(added to this list dynamically, see `viewZoomPicker`) — same
`50%`/`100%`/`200%` reference points `AnimationStudio`'s own
`zoomLevels` offers.
-}
zoomLevels : List Float
zoomLevels =
    [ 0.5, 1, 2 ]


{-| `flags` is whatever `scene-studio.html`'s own bootstrap script read
out of `localStorage` before starting the Elm app -- the last scene
file name saved by `saveLastSceneFileName`, or `Nothing` if there
isn't one yet (first run, or `localStorage` cleared). When present, it
names one of the checked-in files under `Delores/`, so it's fetched
over `Http` exactly the way this tool used to always fetch
`AStreet.json`; any failure there (missing/renamed/moved file, bad
JSON) just falls back to the ordinary blank slate rather than showing
an error the user never asked to see -- they didn't just drop
anything, this is an automatic background retry of what they had open
last time.
-}
init : Maybe String -> ( Model, Cmd Msg )
init lastSceneFileName =
    let
        model : Model
        model =
            { scene = NotLoaded
            , spriteSheet = NotLoaded
            , zoom = 1
            , selectedObjectName = Nothing
            , hiddenLayerZOrders = Set.empty
            , ambientLightEnabled = False
            , lightsVisible = False
            , walkboxesVisible = False
            , autoCenterObjects = False
            , inspectorTab = SceneTab
            , objectFilter = ""
            , isDraggingOver = False
            , selectedSceneFile = Nothing
            , sceneFileName = Nothing
            }
    in
    case lastSceneFileName of
        Just fileName ->
            ( { model | scene = Loading, sceneFileName = Just fileName }
            , Http.get
                { url = "./" ++ Manifest.baseFolder ++ "/Scenes/" ++ fileName
                , expect = Http.expectJson GotRememberedScene (Codec.decoder Scene.codec)
                }
            )

        Nothing ->
            ( model, Cmd.none )


{-| Fetches the spritesheet a _decoded_ scene names via its own `sheet`
field (a bare name, e.g. `"AStreet"` — confirmed directly against both
real scene files) -- the same URL shape `init` used to build for the
one fixed scene it loaded, just triggered once a scene is actually
known instead of unconditionally at startup.
-}
fetchSpriteSheetCmd : Scene -> Cmd Msg
fetchSpriteSheetCmd scene =
    Http.get
        { url = "./" ++ Manifest.baseFolder ++ "/SpriteSheets/" ++ scene.sheet ++ ".json"
        , expect = Http.expectJson GotSpriteSheet (Codec.decoder SpriteSheet.codec)
        }


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        SelectedSceneFile file ->
            ( { model | selectedSceneFile = Just file }, Cmd.none )

        UploadSelectedSceneFile ->
            case model.selectedSceneFile of
                Just file ->
                    ( { model | selectedSceneFile = Nothing, isDraggingOver = False }
                    , Task.perform (GotDroppedSceneFileContent (File.name file)) (File.toString file)
                    )

                Nothing ->
                    ( model, Cmd.none )

        DroppedSceneFile file ->
            ( { model | isDraggingOver = False, selectedSceneFile = Just file }
            , Task.perform (GotDroppedSceneFileContent (File.name file)) (File.toString file)
            )

        GotDroppedSceneFileContent fileName raw ->
            case Codec.decodeString Scene.codec raw of
                Ok scene ->
                    -- A drop replaces whatever was loaded before (see this
                    -- module's own doc) -- every field that's specific to
                    -- the *previous* scene resets here too, not just
                    -- `scene`/`spriteSheet`, so a stale selection/filter/
                    -- hidden-layer set from the old scene can't leak into
                    -- the new one.
                    ( { model
                        | scene = Loaded scene
                        , spriteSheet = Loading
                        , zoom = toFloat scene.pixelScale
                        , selectedObjectName = Nothing
                        , hiddenLayerZOrders = Set.empty
                        , ambientLightEnabled = False
                        , lightsVisible = False
                        , walkboxesVisible = False
                        , inspectorTab = SceneTab
                        , objectFilter = ""
                        , sceneFileName = Just fileName
                      }
                    , Cmd.batch [ fetchSpriteSheetCmd scene, saveLastSceneFileName fileName ]
                    )

                Err error ->
                    ( { model | scene = Failed (Decode.errorToString error), spriteSheet = NotLoaded }
                    , Cmd.none
                    )

        DragEnteredDropZone ->
            ( { model | isDraggingOver = True }, Cmd.none )

        DragLeftDropZone ->
            ( { model | isDraggingOver = False }, Cmd.none )

        GotRememberedScene (Ok scene) ->
            ( { model | scene = Loaded scene, spriteSheet = Loading, zoom = toFloat scene.pixelScale }
            , fetchSpriteSheetCmd scene
            )

        GotRememberedScene (Err _) ->
            -- The remembered file is gone, renamed, or no longer valid --
            -- this was an automatic background retry, not something the
            -- user asked for, so it fails quietly into the ordinary blank
            -- slate rather than showing an error for a load they never
            -- triggered themselves.
            ( { model | scene = NotLoaded, sceneFileName = Nothing }, Cmd.none )

        PickedZoom zoom ->
            ( { model | zoom = zoom }, centerCameraCmd )

        GotSpriteSheet (Ok sheet) ->
            let
                newModel =
                    { model | spriteSheet = Loaded sheet }
            in
            ( newModel, centerCameraCmdWhenReady newModel )

        GotSpriteSheet (Err err) ->
            ( { model | spriteSheet = Failed (httpErrorToString err) }, Cmd.none )

        CenteredCamera _ ->
            ( model, Cmd.none )

        ClickedScene clientX clientY ->
            ( model, Dom.getElement sceneStageId |> Task.attempt (GotSceneElement clientX clientY) )

        GotSceneElement clientX clientY (Ok element) ->
            case ( model.scene, model.spriteSheet ) of
                ( Loaded scene, Loaded sheet ) ->
                    let
                        sceneX : Float
                        sceneX =
                            (clientX - element.element.x) / model.zoom

                        sceneY : Float
                        sceneY =
                            (clientY - element.element.y) / model.zoom
                    in
                    case smallestObjectAt sceneX sceneY scene sheet of
                        Just name ->
                            ( { model | selectedObjectName = Just name, inspectorTab = ObjectTab }, Cmd.none )

                        Nothing ->
                            ( { model | selectedObjectName = Nothing }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        GotSceneElement _ _ (Err _) ->
            ( model, Cmd.none )

        ToggledLayerVisibility zOrder isVisible ->
            ( { model
                | hiddenLayerZOrders =
                    if isVisible then
                        Set.remove zOrder model.hiddenLayerZOrders

                    else
                        Set.insert zOrder model.hiddenLayerZOrders
              }
            , Cmd.none
            )

        PickedObjectName name ->
            let
                centerCmd =
                    case model.scene of
                        Loaded scene ->
                            if model.autoCenterObjects then
                                scene.objects
                                    |> List.Extra.find (\object -> object.name == name)
                                    |> Maybe.map (\object -> centerOnPointCmd model.zoom object.position)
                                    |> Maybe.withDefault Cmd.none

                            else
                                Cmd.none

                        _ ->
                            Cmd.none
            in
            ( { model | selectedObjectName = Just name, inspectorTab = ObjectTab }, centerCmd )

        AddObject ->
            case model.scene of
                Loaded scene ->
                    let
                        newObject =
                            freshSceneObject scene
                    in
                    ( { model
                        | scene = Loaded { scene | objects = newObject :: scene.objects }
                        , selectedObjectName = Just newObject.name
                        , inspectorTab = ObjectTab
                      }
                    , Cmd.none
                    )

                _ ->
                    ( model, Cmd.none )

        ChangedAmbientLight raw ->
            case model.scene of
                Loaded scene ->
                    let
                        lighting =
                            scene.lighting
                    in
                    ( { model | scene = Loaded { scene | lighting = { lighting | ambient = Color.Extra.fromString raw } } }
                    , Cmd.none
                    )

                _ ->
                    ( model, Cmd.none )

        ToggledAmbientLight isEnabled ->
            ( { model | ambientLightEnabled = isEnabled }, Cmd.none )

        ToggledLights isVisible ->
            ( { model | lightsVisible = isVisible }, Cmd.none )

        ToggledWalkboxes isVisible ->
            ( { model | walkboxesVisible = isVisible }, Cmd.none )

        ToggledAutoCenterObjects isEnabled ->
            ( { model | autoCenterObjects = isEnabled }, Cmd.none )

        ClickedDownloadScene ->
            case model.scene of
                Loaded scene ->
                    ( model
                    , File.Download.string
                        (Maybe.withDefault (scene.name ++ ".json") model.sceneFileName)
                        "application/json"
                        (Codec.encodeToString 4 Scene.codec scene ++ "\n")
                    )

                _ ->
                    ( model, Cmd.none )

        PickedInspectorTab tab focusTab ->
            ( { model | inspectorTab = tab }, Task.attempt FocusedInspectorTab focusTab )

        FocusedInspectorTab _ ->
            ( model, Cmd.none )

        ChangedObjectFilter filter ->
            ( { model | objectFilter = filter }, Cmd.none )

        ChangedObjectId objectId ->
            let
                updatedModel =
                    updateSelectedObject model (\object -> { object | name = objectId })
            in
            ( { updatedModel | selectedObjectName = Just objectId }, Cmd.none )

        ChangedObjectKind raw ->
            ( updateSelectedObject model (\object -> { object | kind = objectKindFromLabel raw }), Cmd.none )

        ChangedZOrder raw ->
            case raw of
                "" ->
                    ( updateSelectedObject model (\object -> { object | zOrder = Nothing }), Cmd.none )

                _ ->
                    case String.toInt raw of
                        Just zOrder ->
                            ( updateSelectedObject model (\object -> { object | zOrder = Just zOrder }), Cmd.none )

                        Nothing ->
                            ( model, Cmd.none )

        ChangedUseDirection raw ->
            ( updateSelectedObject model
                (\object ->
                    { object
                        | useDirection =
                            Direction.directions |> List.Extra.find (\direction -> Direction.name direction == raw)
                    }
                )
            , Cmd.none
            )

        ChangedUsePositionX raw ->
            case String.toFloat raw of
                Just x ->
                    ( updateSelectedObject model
                        (\object -> { object | usePosition = Maybe.map (\v -> { v | x = x }) object.usePosition })
                    , Cmd.none
                    )

                Nothing ->
                    ( model, Cmd.none )

        ChangedUsePositionY raw ->
            case String.toFloat raw of
                Just y ->
                    ( updateSelectedObject model
                        (\object -> { object | usePosition = Maybe.map (\v -> { v | y = y }) object.usePosition })
                    , Cmd.none
                    )

                Nothing ->
                    ( model, Cmd.none )

        ChangedPositionX raw ->
            case String.toFloat raw of
                Just x ->
                    ( updateSelectedObject model
                        (\object ->
                            let
                                position =
                                    object.position
                            in
                            { object | position = { position | x = x } }
                        )
                    , Cmd.none
                    )

                Nothing ->
                    ( model, Cmd.none )

        ChangedPositionY raw ->
            case String.toFloat raw of
                Just y ->
                    ( updateSelectedObject model
                        (\object ->
                            let
                                position =
                                    object.position
                            in
                            { object | position = { position | y = y } }
                        )
                    , Cmd.none
                    )

                Nothing ->
                    ( model, Cmd.none )


{-| Applies `updateFn` to the currently-selected object only, by name,
inside `model.scene`'s own `objects` list -- a no-op when nothing's
selected or the scene hasn't loaded yet. Session-only: there's no save
path back to the on-disk JSON here, so an edit lives only in this
`Model` until the page reloads.
-}
updateSelectedObject : Model -> (ObjectEntry -> ObjectEntry) -> Model
updateSelectedObject model updateFn =
    case model.scene of
        Loaded scene ->
            { model
                | scene =
                    Loaded
                        { scene
                            | objects =
                                List.map
                                    (\object ->
                                        if Just object.name == model.selectedObjectName then
                                            updateFn object

                                        else
                                            object
                                    )
                                    scene.objects
                        }
            }

        _ ->
            model


{-| Fires exactly once, right when the _second_ of `scene`/`spriteSheet`
finishes loading (whichever one that is) -- see `centerCameraCmd`'s own
doc for what it actually does and why.
-}
centerCameraCmdWhenReady : Model -> Cmd Msg
centerCameraCmdWhenReady model =
    case ( model.scene, model.spriteSheet ) of
        ( Loaded _, Loaded _ ) ->
            centerCameraCmd

        _ ->
            Cmd.none


{-| Scrolls the scene stage so its _middle_ is what's initially visible,
matching Wimpy's own default camera framing (confirmed against its
screenshots this session -- centered on the vault, not showing either
edge of the scene) rather than this tool's own previous default of
showing the scene's left edge first (an accident of DOM/scroll order,
not a deliberate choice). Reads the stage's actual rendered size
(`scene`, `Browser.Dom`'s name for a scrollable element's full content
size) and its own visible viewport size, then scrolls to
`(content - viewport) / 2` on each axis -- ordinary scrollbar-centering
math, nothing scene-specific. Only fires once, right as loading
finishes (see `centerCameraCmdWhenReady`); if the browser window is
resized afterward, the scroll position doesn't re-center -- matching
that this is a one-time initial framing, not a feature that tracks the
viewport continuously.
-}
centerCameraCmd : Cmd Msg
centerCameraCmd =
    Dom.getViewportOf sceneViewportId
        |> Task.andThen
            (\{ scene, viewport } ->
                Dom.setViewportOf sceneViewportId
                    (max 0 ((scene.width - viewport.width) / 2))
                    (max 0 ((scene.height - viewport.height) / 2))
            )
        |> Task.attempt CenteredCamera


{-| Scrolls the scene stage so the scene point `point` lands in the
middle of the visible viewport -- what "Auto-center objects" does when
an object is picked from the list. Measures where `point` actually is
on screen (the stage's own rect, already reflecting scroll and zoom,
the same way `ClickedScene` reads it) rather than assuming the stage
starts at the viewport's scroll origin, then scrolls by the difference
from the viewport's center. The browser clamps the result, so an object
near the scene's edge just scrolls as far as it can.
-}
centerOnPointCmd : Float -> Vec2 -> Cmd Msg
centerOnPointCmd zoom point =
    Task.map3
        (\{ viewport } viewportElement stageElement ->
            let
                screenX =
                    stageElement.element.x + point.x * zoom

                screenY =
                    stageElement.element.y + point.y * zoom
            in
            Dom.setViewportOf sceneViewportId
                (viewport.x + screenX - (viewportElement.element.x + viewport.width / 2))
                (viewport.y + screenY - (viewportElement.element.y + viewport.height / 2))
        )
        (Dom.getViewportOf sceneViewportId)
        (Dom.getElement sceneViewportId)
        (Dom.getElement sceneStageId)
        |> Task.andThen identity
        |> Task.attempt CenteredCamera


subscriptions : Model -> Sub Msg
subscriptions _ =
    Sub.none


httpErrorToString : Http.Error -> String
httpErrorToString error =
    case error of
        Http.BadUrl url ->
            "Bad URL: " ++ url

        Http.Timeout ->
            "The request timed out"

        Http.NetworkError ->
            "Network error -- is this being served over http (npm run scene), not opened as a file?"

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
        , style "height" "100vh"

        -- Drop works anytime, not just on the empty-state screen (see
        -- this module's own doc) -- so these listeners live on the
        -- root, not on `viewEmptyState`. `dragover` must call
        -- `preventDefault` or the browser refuses to fire `drop` at
        -- all; reusing `DragEnteredDropZone` for that (rather than a
        -- separate no-op `Msg`) also keeps the hover highlight in sync
        -- with what's actually a valid drop target.
        , preventDefaultOn "dragover" (Decode.succeed ( DragEnteredDropZone, True ))
        , preventDefaultOn "dragleave" (Decode.succeed ( DragLeftDropZone, True ))
        , preventDefaultOn "drop" (Decode.map (\msg -> ( msg, True )) sceneFileDecoder)
        ]
        (case ( model.scene, model.spriteSheet ) of
            ( Loaded scene, Loaded sheet ) ->
                viewLoadedLayout model scene sheet

            ( Failed err, _ ) ->
                [ viewEmptyState model.isDraggingOver (viewErrorMessage ("Couldn't load scene: " ++ err)) ]

            ( _, Failed err ) ->
                [ viewEmptyState model.isDraggingOver (viewErrorMessage ("Couldn't load sprite sheet: " ++ err)) ]

            ( NotLoaded, _ ) ->
                [ viewEmptyState model.isDraggingOver (viewMessage "No scene loaded. Drop a scene JSON file here") ]

            _ ->
                [ viewEmptyState model.isDraggingOver (viewMessage "Loading…") ]
        )


{-| The standard `elm/file` drag-and-drop shape, straight from its own
package doc -- the dropped file's raw text content is read
asynchronously afterward, in `update`'s own `DroppedSceneFile`
handling (`File.toString`), not here.
-}
sceneFileDecoder : Decode.Decoder Msg
sceneFileDecoder =
    Decode.at [ "dataTransfer", "files" ] (Decode.index 0 File.decoder)
        |> Decode.map DroppedSceneFile


{-| The toolbar across the whole window, and below it the objects panel,
the stage and the inspector side by side -- only reachable once both
`scene` and `spriteSheet` are `Loaded` (see `view`'s own `case`).
`min-height: 0` on the row lets the panels scroll inside it rather than
stretch the page past the window.
-}
viewLoadedLayout : Model -> Scene -> SpriteSheet -> List (Html Msg)
viewLoadedLayout model scene sheet =
    [ div
        [ style "display" "flex"
        , style "flex-direction" "column"
        , style "flex" "1"
        , style "min-width" "0"
        ]
        [ viewToolbar model scene
        , div
            [ style "display" "flex"
            , style "flex" "1"
            , style "min-height" "0"
            ]
            [ viewObjectsListPanel model scene
            , div
                [ -- The scene is almost always wider (and can be taller) than
                  -- the browser window at `zoom`, so this is a real scrollable
                  -- viewport onto it, not just a layout box -- `id` lets
                  -- `centerCameraCmd` read/set its scroll position once
                  -- loading (or a zoom change) finishes, landing on the
                  -- scene's middle instead of its left edge (see that
                  -- function's own doc). `centerCameraCmd` only has scroll
                  -- scene to work with when the (scaled) scene is actually
                  -- bigger than this viewport, though -- at a small enough
                  -- `zoom` the whole scene fits, and without help it would
                  -- just sit pinned at this container's own top-left flow
                  -- position instead of the middle of the leftover space.
                  -- `display: flex` + centered `align-items`/
                  -- `justify-content` covers that case directly, and doesn't
                  -- fight `centerCameraCmd`'s own scroll-position centering
                  -- for the overflowing case -- confirmed live, scrolling
                  -- still reaches every edge of an oversized, flex-centered
                  -- scene.
                  id sceneViewportId
                , style "flex" "1"
                , style "min-width" "0"
                , style "display" "flex"
                , style "align-items" "center"
                , style "justify-content" "center"
                , style "overflow" "auto"
                , style "background" "#1e1e1e"
                ]
                [ viewScene model.zoom model.selectedObjectName model.hiddenLayerZOrders model.ambientLightEnabled model.lightsVisible model.walkboxesVisible scene sheet ]
            , viewInspector model
            ]
        ]
    ]


{-| The whole app while there's no fully-loaded scene+spritesheet yet
(startup, a decode/fetch error, or a fetch in flight) -- no toolbar
(nothing to zoom yet), no sidebar (nothing to inspect yet), just the
same dark stage background with a centered message, filling the same
`flex: 1` extent the toolbar+stage column normally would. `view`'s own
root carries the drag/drop listeners, not this div, so the message
area doesn't need its own -- but the hover highlight (a lighter
background + a dashed border, confirming the target is "live" before
the file is released) is drawn here, since it only makes sense right
around the message itself.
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
                "#2a2a2a"

             else
                "#1e1e1e"
            )
        ]
        [ div
            [ style "display" "flex"
            , style "flex-direction" "column"
            , style "align-items" "center"
            , style "gap" "1rem"
            ]
            [ messageView
            , Html.input
                [ type_ "file"
                , Html.Attributes.accept ".json,application/json"
                , on "change" (Decode.at [ "target", "files" ] (Decode.index 0 File.decoder) |> Decode.map SelectedSceneFile)
                , style "display" "block"
                ]
                []
            , Html.button
                [ Html.Events.onClick UploadSelectedSceneFile
                , style "padding" "0.5rem 1rem"
                , style "border" "1px solid #ccc"
                , style "border-radius" "0.25rem"
                , style "background" "#eee"
                , style "cursor" "pointer"
                ]
                [ text "Upload" ]
            ]
        ]


viewToolbar : Model -> Scene -> Html Msg
viewToolbar model scene =
    div
        [ style "display" "flex"
        , style "align-items" "center"
        , style "gap" "2rem"
        , style "padding" "0.625rem 1rem"
        , style "border-bottom" "1px solid #ccc"
        , style "background" "#eee"

        -- , style "font-size" "var(--text-sm)"
        ]
        [ text ("Scene: " ++ scene.name)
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
        , Html.label
            [ style "display" "flex"
            , style "align-items" "center"
            , style "gap" "0.5rem"
            , style "cursor" "pointer"
            , style "font-size" "var(--text-base)"
            ]
            [ Html.input
                [ type_ "checkbox"
                , checked model.autoCenterObjects
                , onCheck ToggledAutoCenterObjects
                ]
                []
            , text "Auto-center objects"
            ]
        , viewDownloadSceneButton
        ]


{-| Saves the scene as edited, under the name it was loaded from. The
codec writes the scene files' own key order and `JSON.stringify`'s
4-space indent (plus the files' trailing newline), so an unedited scene
downloads byte-identical to its file, and a diff shows only the edits.
-}
viewDownloadSceneButton : Html Msg
viewDownloadSceneButton =
    Html.button
        [ Html.Events.onClick ClickedDownloadScene
        , style "margin-left" "auto"
        , style "display" "flex"
        , style "align-items" "center"
        , style "gap" "0.5rem"
        , style "font-size" "var(--text-base)"
        , style "padding" "0.5rem 1rem"
        , style "border" "1px solid #ccc"
        , style "border-radius" "0.25rem"
        , style "background" "white"
        , style "cursor" "pointer"
        ]
        [ Phosphor.downloadSimple Phosphor.Regular |> Phosphor.toHtml []
        , text "Download scene"
        ]


{-| Defaults to the scene's own `pixelScale` (see `update`'s `GotScene`
handling) -- scene art is native-pixel-tiny, so its own scale is usually
the most useful starting point, same reasoning `AnimationStudio`'s own
zoom picker doc already gives for defaulting away from 100%. The fixed
`zoomLevels` (`50%`/`100%`/`200%`) are offered _alongside_ that native
value (via `List.Extra.unique`, guarding the rare case they coincide)
specifically so the user can zoom back out when `pixelScale` itself
makes the scene too big to see all at once -- the actual point of this
picker.
-}
viewZoomPicker : Model -> Html Msg
viewZoomPicker model =
    case model.scene of
        Loaded scene ->
            select
                [ onInput (\raw -> PickedZoom (String.toFloat raw |> Maybe.withDefault model.zoom))
                , style "font-size" "var(--text-base)"
                , style "padding" "0.5rem"
                , style "border" "1px solid #ccc"
                , style "border-radius" "0.25rem"
                , style "background" "white"
                ]
                (toFloat scene.pixelScale
                    :: zoomLevels
                    |> List.Extra.unique
                    |> List.sort
                    |> List.map
                        (\level ->
                            option
                                [ value (String.fromFloat level), selected (level == model.zoom) ]
                                [ text (String.fromInt (round (level * 100)) ++ "%") ]
                        )
                )

        NotLoaded ->
            text ""

        Loading ->
            text ""

        Failed _ ->
            text ""


viewMessage : String -> Html msg
viewMessage message =
    div
        [ style "padding" "1rem"
        , style "font-size" "var(--text-lg)"
        , style "color" "#ccc"
        ]
        [ text message ]


{-| Same as `viewMessage`, but red -- for a failed JSON drop or a failed
network request (see `view`'s own `Failed` branches), so an actual
error reads differently at a glance from the blank-slate/"Loading…"
copy `viewMessage` is otherwise used for.
-}
viewErrorMessage : String -> Html msg
viewErrorMessage message =
    div
        [ style "padding" "1rem"
        , style "font-size" "var(--text-lg)"
        , style "color" "#f66"
        ]
        [ text message ]


{-| A right-hand sidebar showing the currently-selected object's
geometry -- attached to the page's own right edge (a sibling of the
toolbar+stage column in `view`, not nested inside the stage area),
spanning the full page height, the same "Inspector" idea `Editor.elm`
already has for the live game, but only the fields that still mean
something here (see the field-by-field comparison from the earlier
report): `Id`/`Kind`/`Position`/`zOrder`/`Hotspot`/`Use Position`/
`Use Direction` -- `Editor`'s own `Pivot`, `Allow Scaling`, current
`Direction`, `Sprite Index`, and every "Game Logic" row (`Description`,
`Text Color`, `Default Verb`, `Visible?`, `Interactive?`, `Room`) are
all live-runtime-actor or Zak-script-layer concepts `ObjectEntry`
simply doesn't carry, so they're not ported here at all, rather than
shown blank.
-}
viewObjectsListPanel : Model -> Scene -> Html Msg
viewObjectsListPanel model scene =
    div
        [ style "flex" "0 0 20rem"
        , style "border-right" "1px solid #ccc"
        , style "background" "#eee"
        , style "overflow-y" "auto"
        ]
        [ viewObjectsSection model.objectFilter model.selectedObjectName scene ]


{-| Two tabs, so each group gets the whole panel: the selected object's
fields, and the scene's own. `Accessibility.Tabs` gives them the WAI-ARIA
tabs roles and keyboard behavior (arrow keys, Home, End), and the focus
task `PickedInspectorTab` runs; the look is ours, through `Tabs.html`.
Selecting an object switches to its tab (see `update`). Each panel
scrolls on its own, `display: none` while its tab isn't active.
-}
viewInspector : Model -> Html Msg
viewInspector model =
    div
        [ style "display" "flex"
        , style "flex-direction" "column"
        , style "flex" "0 0 20rem"
        , style "min-height" "0"
        , style "border-left" "1px solid #ccc"
        , style "background" "#eee"
        ]
        [ Tabs.view
            (Tabs.html
                { container =
                    [ style "display" "flex"
                    , style "flex-direction" "column"
                    , style "flex" "1"
                    , style "min-height" "0"
                    ]
                , tabList =
                    [ style "display" "flex"
                    , style "border-bottom" "1px solid #ccc"
                    ]
                , tab =
                    \isActive ->
                        [ style "flex" "1"
                        , style "padding" "0.625rem"
                        , style "margin-bottom" "-1px"
                        , style "border" "none"
                        , style "border-bottom"
                            (if isActive then
                                "2px solid #222"

                             else
                                "2px solid transparent"
                            )
                        , style "background" "none"
                        , style "font-family" "inherit"
                        , style "font-size" "var(--text-base)"
                        , style "color"
                            (if isActive then
                                "#222"

                             else
                                "#666"
                            )
                        , style "cursor" "pointer"
                        ]
                , panel =
                    \isActive ->
                        if isActive then
                            [ style "flex" "1"
                            , style "min-height" "0"
                            , style "overflow-y" "auto"
                            ]

                        else
                            [ style "display" "none" ]
                }
            )
            { label = Tabs.label "Inspector"
            , tabs =
                [ { tag = ObjectTab
                  , id = "inspector-object"
                  , label = text "Object"
                  , panel = viewObjectPanel model
                  , focusable = selectedObject model == Nothing
                  }
                , { tag = SceneTab
                  , id = "inspector-scene"
                  , label = text "Scene"
                  , panel = viewScenePanel model
                  , focusable = False
                  }
                ]
            , active = model.inspectorTab
            , onChange = PickedInspectorTab
            , orientation = Tabs.Horizontal
            , activation = Tabs.Automatic
            }
        ]


viewObjectPanel : Model -> Html Msg
viewObjectPanel model =
    case selectedObject model of
        Just object ->
            viewObjectFields object

        Nothing ->
            div
                [ style "padding" "0.75rem"
                , style "color" "#666"
                , style "font-style" "italic"
                ]
                [ text "No object selected — pick one from the list, or click one in the scene." ]


viewScenePanel : Model -> Html Msg
viewScenePanel model =
    case model.scene of
        Loaded scene ->
            div []
                [ viewSceneSection model.ambientLightEnabled model.lightsVisible model.walkboxesVisible scene
                , viewLayersSection model.hiddenLayerZOrders scene
                ]

        _ ->
            text ""


{-| Every object in the scene, by name, selectable directly from this
list -- the fallback `Wimpy`'s own "Objects" panel offers, and the one
this tool needs too: on-stage click-selection (`smallestObjectAt`) is
bounding-box-based and, even after excluding `Prop` from it, still
can't always land on the exact object a click "looks like" it should
hit. Picking by name here sidesteps hit-testing entirely -- it works
for every kind (`Prop`/`Trigger`/`Spot` included, not just the
`Default` objects click-selection is scoped to), since there's no
geometry involved at all, just `scene.objects` and a name match.

The filter box matters in practice, not just for parity with Wimpy:
`AStreet` alone has 122 objects, `Bank` 44 -- scrolling to find one by
eye stops being practical well before that.

-}
viewObjectsSection : String -> Maybe String -> Scene -> Html Msg
viewObjectsSection filterText selectedObjectName scene =
    let
        matchesFilter : ObjectEntry -> Bool
        matchesFilter object =
            String.contains (String.toLower filterText) (String.toLower object.name)
    in
    div [ style "padding" "0.75rem" ]
        [ div
            [ style "position" "sticky"
            , style "top" "0"
            , style "background" "#eee"
            , style "z-index" "1"
            , style "display" "flex"
            , style "align-items" "center"
            , style "justify-content" "space-between"
            , style "gap" "0.5rem"
            ]
            [ Html.h2
                [ style "font-size" "var(--text-sm)"
                , style "margin" "0"
                , style "text-transform" "uppercase"
                , style "color" "#666"
                ]
                [ text "Objects" ]
            , Html.button
                [ Html.Events.onClick AddObject
                , style "padding" "0.25rem 0.5rem"
                , style "border" "1px solid #ccc"
                , style "border-radius" "0.25rem"
                , style "background" "#fff"
                , style "cursor" "pointer"
                , style "display" "inline-flex"
                , style "align-items" "center"
                , style "justify-content" "center"
                , Html.Attributes.title "Add a new object"
                ]
                [ Phosphor.plus Phosphor.Regular |> Phosphor.toHtml [] ]
            ]
        , Html.input
            [ Html.Attributes.type_ "text"
            , Html.Attributes.placeholder "Filter…"
            , Html.Attributes.value filterText
            , onInput ChangedObjectFilter
            , type_ "search"
            , style "width" "100%"
            , style "box-sizing" "border-box"
            , style "padding" "0.375rem 0.5rem"
            , style "border" "1px solid #ccc"
            , style "border-radius" "0.25rem"
            , style "margin" "0.75rem 0 0.5rem 0"
            ]
            []
        , div
            [ style "border" "1px solid #eee"
            , style "border-radius" "0.25rem"
            ]
            (scene.objects
                |> List.filter matchesFilter
                |> List.map (viewObjectRow selectedObjectName)
            )
        ]


viewObjectRow : Maybe String -> ObjectEntry -> Html Msg
viewObjectRow selectedObjectName object =
    let
        isSelected : Bool
        isSelected =
            selectedObjectName == Just object.name

        badgeView : Html Msg
        badgeView =
            case object.kind of
                Default ->
                    text ""

                Prop ->
                    viewKindBadge "Prop" "#f3e8ff" "#7c3aed"

                Trigger ->
                    viewKindBadge "Trigger" "#e0f2fe" "#0369a1"

                Spot ->
                    viewKindBadge "Spot" "#dcfce7" "#15803d"
    in
    div
        [ Html.Events.onClick (PickedObjectName object.name)
        , style "padding" "0.25rem 0.5rem"
        , style "cursor" "pointer"
        , style "background"
            (if isSelected then
                "#cceeff"

             else
                "white"
            )
        , style "display" "flex"
        , style "align-items" "center"
        , style "justify-content" "space-between"
        , style "gap" "0.5rem"
        ]
        [ Html.span [ style "overflow" "hidden", style "text-overflow" "ellipsis", style "white-space" "nowrap" ] [ text object.name ]
        , badgeView
        ]


viewKindBadge : String -> String -> String -> Html Msg
viewKindBadge label backgroundColor textColor =
    Html.span
        [ style "display" "inline-flex"
        , style "align-items" "center"
        , style "justify-content" "center"
        , style "padding" "0.125rem 0.375rem"
        , style "border-radius" "999px"
        , style "font-size" "0.75rem"
        , style "line-height" "1"
        , style "font-weight" "600"
        , style "letter-spacing" "0.02em"
        , style "text-transform" "uppercase"
        , style "background" backgroundColor
        , style "color" textColor
        ]
        [ text label ]


{-| Scene-level properties, at the top of the inspector's Scene tab --
the scene's lighting: its ambient color and its lights (`viewLightsRows`), structured like `viewLayersSection`'s own list
of rows (a checkbox row per item, `viewLayerRow`) rather than the
"Properties" table, since that's the layout the ambient light row itself
now follows (see `viewAmbientLightRow`).
-}
viewSceneSection : Bool -> Bool -> Bool -> Scene -> Html Msg
viewSceneSection ambientLightEnabled lightsVisible walkboxesVisible scene =
    div [ style "padding" "0.75rem" ]
        [ Html.h2
            [ style "font-size" "var(--text-sm)"
            , style "margin" "0 0 .75rem 0"
            , style "text-transform" "uppercase"
            , style "color" "#666"
            ]
            [ text "Scene" ]
        , viewAmbientLightRow ambientLightEnabled scene.lighting.ambient
        , viewLightsRows lightsVisible scene.lighting.lights
        , viewWalkboxesRow walkboxesVisible scene.walkboxes
        ]


{-| A "Walkboxes" checkbox, laid out like `viewLightsRows`' own, toggling
`viewWalkboxesOverlay` on the stage. Disabled for a scene with no
walkboxes.
-}
viewWalkboxesRow : Bool -> List Walkbox -> Html Msg
viewWalkboxesRow walkboxesVisible walkboxes =
    div
        [ style "display" "flex"
        , style "align-items" "center"
        , style "gap" "0.5rem"
        , style "padding" "0.5rem"
        ]
        [ Html.label
            [ style "display" "flex"
            , style "align-items" "center"
            , style "gap" "0.5rem"
            , style "cursor" "pointer"
            , style "flex" "1"
            ]
            [ Html.input
                [ type_ "checkbox"
                , checked (walkboxesVisible && not (List.isEmpty walkboxes))
                , Html.Attributes.disabled (List.isEmpty walkboxes)
                , onCheck ToggledWalkboxes
                ]
                []
            , text ("Walkboxes (" ++ String.fromInt (List.length walkboxes) ++ ")")
            ]
        ]


{-| A "Lights" checkbox, laid out like `viewAmbientLightRow`'s, toggling
`viewLightsOverlay` on the stage -- then one read-only row per light: its
`id` (what DeloresDev's `roomLightEnable(id, ...)` takes), a color
swatch, the inner/outer radii, and whether it's clipped or flickers.
Disabled, with no rows, for a scene with no lights.
-}
viewLightsRows : Bool -> List Light -> Html Msg
viewLightsRows lightsVisible lights =
    let
        lightRow light =
            div
                [ style "display" "flex"
                , style "align-items" "center"
                , style "gap" "0.5rem"
                , style "padding" "0.25rem 0.5rem 0.25rem 2rem"
                , style "font-size" "var(--text-sm)"
                ]
                [ text ("#" ++ String.fromInt light.id)
                , div
                    [ style "width" "1rem"
                    , style "height" "1rem"
                    , style "flex-shrink" "0"
                    , style "border" "1px solid #ccc"
                    , style "border-radius" "0.25rem"
                    , style "background-color" (lightColor light.color)
                    ]
                    []
                , text
                    (String.join " · "
                        (("r " ++ String.fromFloat light.innerRadius ++ "–" ++ String.fromFloat light.outerRadius)
                            :: List.filterMap identity
                                [ Maybe.map (\_ -> "clipped") light.clipping
                                , Maybe.map (\_ -> "flickers") light.flicker
                                ]
                        )
                    )
                ]
    in
    div []
        (div
            [ style "display" "flex"
            , style "align-items" "center"
            , style "gap" "0.5rem"
            , style "padding" "0.5rem"
            ]
            [ Html.label
                [ style "display" "flex"
                , style "align-items" "center"
                , style "gap" "0.5rem"
                , style "cursor" "pointer"
                , style "flex" "1"
                ]
                [ Html.input
                    [ type_ "checkbox"
                    , checked (lightsVisible && not (List.isEmpty lights))
                    , Html.Attributes.disabled (List.isEmpty lights)
                    , onCheck ToggledLights
                    ]
                    []
                , text ("Lights (" ++ String.fromInt (List.length lights) ++ ")")
                ]
            ]
            :: (if lightsVisible then
                    List.map lightRow lights

                else
                    []
               )
        )


{-| A light's color as a CSS hex, without the alpha pair: lights have
no transparency (DeloresDev's alpha is 0 on every one).
-}
lightColor : Color -> String
lightColor color =
    String.left 7 (Color.Extra.toString color)


{-| Laid out like `viewLayerRow`: a checkbox immediately left of its own
label (both wrapped in one `Html.label`, so clicking the "Ambient Light"
text toggles it too, same as clicking a layer's name) -- here toggling
the preview on/off, not editing `Scene` data, so unchecking it only stops
`viewAmbientLightOverlay` from rendering (see `viewScene`), it doesn't
clear or disable the color itself. The swatch (filled via the same
`#rrggbbaa` hex `Color.Extra.toString` produces, which browsers render fine as a
CSS color) and hex text input sit outside that label, at the row's own
end -- `Color.Extra.fromString` is total, so every keystroke just re-derives a
`Color` the same way decoding a scene file already does, no separate
validation needed.
-}
viewAmbientLightRow : Bool -> Color -> Html Msg
viewAmbientLightRow ambientLightEnabled ambientLight =
    div
        [ style "display" "flex"
        , style "align-items" "center"
        , style "gap" "0.5rem"
        , style "padding" "0.5rem"
        ]
        [ Html.label
            [ style "display" "flex"
            , style "align-items" "center"
            , style "gap" "0.5rem"
            , style "cursor" "pointer"
            , style "flex" "1"
            ]
            [ Html.input
                [ type_ "checkbox"
                , checked ambientLightEnabled
                , onCheck ToggledAmbientLight
                ]
                []
            , text "Ambient Light"
            ]
        , div
            [ style "width" "1rem"
            , style "height" "1rem"
            , style "flex-shrink" "0"
            , style "border" "1px solid #ccc"
            , style "border-radius" "0.25rem"
            , style "background-color" (Color.Extra.toString ambientLight)
            ]
            []
        , Html.input
            [ type_ "text"
            , value (Color.Extra.toString ambientLight)
            , onInput ChangedAmbientLight
            , style "width" "8ch"
            , style "text-transform" "uppercase"
            , style "font-size" "var(--text-sm)"
            , style "padding" "0.25rem"
            , style "border" "1px solid #ccc"
            , style "border-radius" "0.25rem"
            ]
            []
        ]


{-| Every layer in the scene (background included, see `allSceneLayers`),
each with a checkbox to hide/show just that layer's own graphics --
purely a display filter applied in `viewScene`, not tied to any
object (per current data model, layers don't carry a list of objects
of their own -- see this module's own doc).
-}
viewLayersSection : Set Int -> Scene -> Html Msg
viewLayersSection hiddenLayerZOrders scene =
    div
        [ style "padding" "0.75rem"
        ]
        [ Html.h2
            [ style "font-size" "var(--text-sm)"
            , style "margin" "0 0 .75rem 0"
            , style "text-transform" "uppercase"
            , style "color" "#666"
            ]
            [ text "Layers" ]
        , div [] (allSceneLayers scene |> List.indexedMap (viewLayerRow hiddenLayerZOrders))
        ]


viewLayerRow : Set Int -> Int -> LayerEntry -> Html Msg
viewLayerRow hiddenLayerZOrders index layer =
    Html.label
        [ style "display" "flex"
        , style "align-items" "center"
        , style "gap" "0.5rem"
        , style "padding" "0.5rem"

        -- , style "font-size" "var(--text-sm)"
        , style "cursor" "pointer"
        , style "background" (zebraBackground index)
        ]
        [ Html.input
            [ type_ "checkbox"
            , checked (not (Set.member layer.zOrder hiddenLayerZOrders))
            , onCheck (ToggledLayerVisibility layer.zOrder)
            ]
            []
        , Html.span
            [ style "min-width" "0"
            , style "white-space" "nowrap"
            , style "overflow" "hidden"
            , style "text-overflow" "ellipsis"
            ]
            [ text (layerLabel layer) ]
        , Html.span
            [ style "margin-left" "auto"
            , style "color" "#888"
            , style "font-size" "var(--text-sm)"
            ]
            [ text (String.fromInt layer.zOrder) ]
        ]


{-| The synthetic background entry (see `allSceneLayers`) always has
`zOrder = 0` and reuses the scene's own `background` frame names as
its `name` -- labeled "Background" instead of joining those names,
which would otherwise duplicate what the stage already shows.
-}
layerLabel : LayerEntry -> String
layerLabel layer =
    if layer.zOrder == 0 then
        "Background"

    else
        String.join ", " layer.names


{-| The currently-selected object's full data, looked up by name in
the loaded `Scene` -- `Model.selectedObjectName` only keeps the name
(set by `viewObject`'s own `onClick`), not a copy of the object itself,
so there's exactly one source of truth for its data.
-}
selectedObject : Model -> Maybe ObjectEntry
selectedObject model =
    case ( model.scene, model.selectedObjectName ) of
        ( Loaded scene, Just objectName ) ->
            scene.objects |> List.filter (\object -> object.name == objectName) |> List.head

        _ ->
            Nothing


freshSceneObject : Scene -> ObjectEntry
freshSceneObject scene =
    let
        defaultName : String
        defaultName =
            if List.any (\object -> object.name == "NewObject") scene.objects then
                nextAvailableObjectName 2 scene

            else
                "NewObject"

        defaultZOrder : Maybe Int
        defaultZOrder =
            scene.objects
                |> List.filterMap .zOrder
                |> List.maximum
                |> Maybe.map ((+) 1)
                |> Maybe.withDefault 1
                |> Just
    in
    { name = defaultName
    , kind = Default
    , position = Vector2.vec2 (scene.size.x / 2) (scene.size.y / 2)
    , usePosition = Nothing
    , hotspot = Just defultHotspot
    , useDirection = Nothing
    , zOrder = defaultZOrder
    , animations = []
    , layer = Nothing
    }


nextAvailableObjectName : Int -> Scene -> String
nextAvailableObjectName index scene =
    let
        candidate : String
        candidate =
            "NewObject" ++ String.fromInt index
    in
    if List.any (\object -> object.name == candidate) scene.objects then
        nextAvailableObjectName (index + 1) scene

    else
        candidate


objectInspectorRows : ObjectEntry -> List ( String, Html Msg )
objectInspectorRows object =
    [ ( "Id"
      , Html.input
            [ type_ "text"
            , value object.name
            , onInput ChangedObjectId
            , style "width" "100%"
            , style "box-sizing" "border-box"
            , style "font-size" "var(--text-sm)"
            , style "padding" "0.25rem"
            , style "border" "1px solid #ccc"
            , style "border-radius" "0.25rem"
            ]
            []
      )
    , ( "Kind", viewObjectKindField object.kind )
    , ( "Position", viewPositionFields object.position )
    , ( "zOrder", viewZOrderField object.zOrder )
    , ( "Hotspot", text (maybeFieldText rectText object.hotspot) )
    , ( "Use Position", viewUsePositionFields object.usePosition )
    , ( "Use Direction", viewUseDirectionField object.useDirection )
    ]
        |> List.filter (showInspectorRow object.kind)


showInspectorRow : ObjectKind -> ( String, Html Msg ) -> Bool
showInspectorRow kind ( label, _ ) =
    case ( kind, label ) of
        ( Spot, "zOrder" ) ->
            False

        ( Spot, "Hotspot" ) ->
            False

        ( Spot, "Use Position" ) ->
            False

        ( Prop, "Hotspot" ) ->
            False

        ( Prop, "Use Position" ) ->
            False

        ( Prop, "Use Direction" ) ->
            False

        _ ->
            True


viewObjectFields : ObjectEntry -> Html Msg
viewObjectFields object =
    div [ style "padding" "0.75rem" ]
        [ Html.h2
            [ style "font-size" "var(--text-sm)"
            , style "margin" "0 0 .75rem 0"
            , style "text-transform" "uppercase"
            , style "color" "#666"
            ]
            [ text "Properties" ]
        , Html.table [ style "width" "100%", style "border-collapse" "collapse" ]
            (objectInspectorRows object |> List.indexedMap viewFieldRow)
        ]


{-| The value cell holds arbitrary `Html`, not just plain text --
`viewObjectFields` passes `text someString` for the read-only fields
and the actual editable widget (a pair of number inputs, a `<select>`)
for "Position"/"Use Position"/"Use Direction". Alternates a pure white
background with a transparent one by row `index` (see `zebraBackground`)
rather than a per-row `border-bottom` divider -- the sidebar's own
background (`#eee`, see `viewInspector`) shows through on the
transparent rows, so the stripe is still visible without a hard line.
-}
viewFieldRow : Int -> ( String, Html Msg ) -> Html Msg
viewFieldRow index ( label, content ) =
    Html.tr [ style "background" (zebraBackground index) ]
        [ Html.th
            [ style "text-align" "left"
            , style "padding" "0.5rem"

            -- , style "font-size" "var(--text-sm)"
            , style "font-weight" "normal"
            , style "color" "#666"
            , style "white-space" "nowrap"
            , style "vertical-align" "middle"
            ]
            [ text label ]
        , Html.td
            [ style "padding" "0.5rem"

            -- , style "font-size" "var(--text-sm)"
            , style "text-align" "right"
            , style "word-break" "break-word"
            ]
            [ content ]
        ]


{-| Pure white on even rows, transparent on odd ones -- shared by
`viewFieldRow` (the Properties table) and `viewLayerRow` (the Layers
list) for one consistent zebra-striping rule.
-}
zebraBackground : Int -> String
zebraBackground index =
    if modBy 2 index == 0 then
        "white"

    else
        "transparent"


viewObjectKindField : ObjectKind -> Html Msg
viewObjectKindField kind =
    select
        [ onInput ChangedObjectKind
        , style "font-size" "var(--text-sm)"
        , style "padding" "0.25rem"
        , style "border" "1px solid #ccc"
        , style "border-radius" "0.25rem"
        ]
        (List.map
            (\objectKind ->
                option
                    [ value (objectKindLabel objectKind)
                    , selected (objectKind == kind)
                    ]
                    [ text (objectKindLabel objectKind) ]
            )
            [ Default, Prop, Trigger, Spot ]
        )


{-| A `<select>` covering every real `Direction`, plus a "—" option for
`Nothing` (not every object has a `useDirection` at all) -- mirrors
`viewZoomPicker`'s own shape (`Direction.name`/`Direction.directions`
stand in for the zoom-level list there).
-}
viewUseDirectionField : Maybe Direction -> Html Msg
viewUseDirectionField useDirection =
    select
        [ onInput ChangedUseDirection
        , style "font-size" "var(--text-sm)"
        , style "padding" "0.25rem"
        , style "border" "1px solid #ccc"
        , style "border-radius" "0.25rem"
        ]
        (option [ value "", selected (useDirection == Nothing) ] [ text "—" ]
            :: List.map
                (\direction ->
                    option
                        [ value (Direction.name direction), selected (useDirection == Just direction) ]
                        [ text (Direction.name direction) ]
                )
                Direction.directions
        )


{-| `position` is never optional (every object has one), so unlike
`viewUsePositionFields` there's no absent case to gate on -- always a
pair of editable number fields.
-}
viewPositionFields : Vec2 -> Html Msg
viewPositionFields position =
    div [ style "display" "flex", style "gap" "0.25rem", style "justify-content" "flex-end" ]
        [ viewNumberField position.x ChangedPositionX
        , viewNumberField position.y ChangedPositionY
        ]


{-| `zOrder` is optional in the scene data model, so it behaves like the
other `Maybe` properties here: the field is editable when present, and an
empty value clears it back to `Nothing`.
-}
viewZOrderField : Maybe Int -> Html Msg
viewZOrderField zOrder =
    Html.input
        [ type_ "number"
        , value (Maybe.withDefault "" (Maybe.map String.fromInt zOrder))
        , onInput ChangedZOrder
        , style "width" "6ch"
        , style "font-size" "var(--text-sm)"
        , style "padding" "0.25rem"
        , style "border" "1px solid #ccc"
        , style "border-radius" "0.25rem"
        ]
        []


{-| Only rendered as editable fields when the object already has a
`usePosition` -- deliberately not offered as a way to invent one from
scratch on an object that doesn't (that reads more like adding a new
property than editing an existing one), so an absent `usePosition`
still just shows "—", same as before.
-}
viewUsePositionFields : Maybe Vec2 -> Html Msg
viewUsePositionFields usePosition =
    case usePosition of
        Nothing ->
            text "—"

        Just position ->
            div [ style "display" "flex", style "gap" "0.25rem", style "justify-content" "flex-end" ]
                [ viewNumberField position.x ChangedUsePositionX
                , viewNumberField position.y ChangedUsePositionY
                ]


{-| `type="number"` rather than plain text so an in-progress, not-yet-
valid keystroke (a lone "-", a trailing ".") is the browser's own
problem to hold onto, not this module's -- `onInput` only reaches
`update` at all once the string parses as a `Float` (see
`ChangedUsePositionX`/`Y`), so a still-invalid intermediate value is
simply not committed yet, rather than being rejected in a way that
fights the user's typing.
-}
viewNumberField : Float -> (String -> Msg) -> Html Msg
viewNumberField currentValue toMsg =
    Html.input
        [ type_ "number"
        , value (String.fromFloat currentValue)
        , onInput toMsg
        , style "width" "6ch"
        , style "font-size" "var(--text-sm)"
        , style "padding" "0.25rem"
        , style "border" "1px solid #ccc"
        , style "border-radius" "0.25rem"
        ]
        []


objectKindLabel : ObjectKind -> String
objectKindLabel kind =
    case kind of
        Default ->
            "Default"

        Prop ->
            "Prop"

        Trigger ->
            "Trigger"

        Spot ->
            "Spot"


objectKindFromLabel : String -> ObjectKind
objectKindFromLabel label =
    case label of
        "Default" ->
            Default

        "Prop" ->
            Prop

        "Trigger" ->
            Trigger

        "Spot" ->
            Spot

        _ ->
            Default


maybeFieldText : (a -> String) -> Maybe a -> String
maybeFieldText toText maybeValue =
    maybeValue |> Maybe.map toText |> Maybe.withDefault "—"


{-| Matches `Editor.elm`'s own `rectView` format exactly (`x;y
WwidthHheight`) -- no reason to invent a different one for the same
kind of value.
-}
rectText : Rect -> String
rectText rect =
    String.fromFloat rect.x
        ++ ";"
        ++ String.fromFloat rect.y
        ++ " W"
        ++ String.fromFloat rect.width
        ++ " H"
        ++ String.fromFloat rect.height


{-| The scene stage, at native pixel size (`size`, unscaled) with
`overflow: hidden` -- clipping any layer wider than the scene itself the
same way the real engine's own camera bounds would -- then magnified by
the current `zoom` (from `Model`, defaulting to `pixelScale`, see
`viewZoomPicker`'s own doc) via `transform: scale(...)`, the same
"outer wrapper sized to the _scaled_ footprint, inner content unscaled"
technique `AnimationStudio`'s `viewCharacter` already uses, for the
same reason: `transform` doesn't affect layout/box size, so the
scrollable parent needs the true on-screen footprint given explicitly.
-}
viewScene : Float -> Maybe String -> Set Int -> Bool -> Bool -> Bool -> Scene -> SpriteSheet -> Html Msg
viewScene zoom selectedObjectName hiddenLayerZOrders ambientLightEnabled lightsVisible walkboxesVisible scene sheet =
    let
        imageUrl : String
        imageUrl =
            "./" ++ Manifest.baseFolder ++ "/SpriteSheets/" ++ sheet.image

        visibleLayers : List LayerEntry
        visibleLayers =
            allSceneLayers scene
                |> List.filter (\layer -> not (Set.member layer.zOrder hiddenLayerZOrders))

        -- Same on/off toggle `viewLayerRow` offers per-layer, just scene-wide
        -- and for the ambient tint overlay instead -- see `viewAmbientLightField`.
        ambientLightOverlay : List (Html msg)
        ambientLightOverlay =
            if ambientLightEnabled then
                [ viewAmbientLightOverlay scene ]

            else
                []

        lightsOverlay : List (Html msg)
        lightsOverlay =
            if lightsVisible then
                [ viewLightsOverlay scene ]

            else
                []

        walkboxesOverlay : List (Html msg)
        walkboxesOverlay =
            if walkboxesVisible then
                [ viewWalkboxesOverlay scene ]

            else
                []

        -- Markers (hotspot/usePosition/useDirection) only for the
        -- currently-selected object, if any -- not every object at once.
        -- With ~120 real objects in a scene like `AStreet`, drawing all of
        -- them unconditionally buried the scene in overlapping crosshairs;
        -- scoping to the selection is also the more useful default now
        -- that the Objects list (`viewObjectsSection`) makes picking any
        -- one of them, by name, cheap.
        selectedMarkers : List (Html msg)
        selectedMarkers =
            scene.objects
                |> List.filter (\object -> Just object.name == selectedObjectName)
                |> List.concatMap viewObjectMarkers
    in
    div
        [ style "width" (px (scene.size.x * zoom))
        , style "height" (px (scene.size.y * zoom))
        ]
        [ div
            [ id sceneStageId
            , style "position" "relative"
            , style "width" (px scene.size.x)
            , style "height" (px scene.size.y)
            , style "overflow" "hidden"
            , style "transform" ("scale(" ++ String.fromFloat zoom ++ ")")
            , style "transform-origin" "top left"
            , style "image-rendering" "pixelated"
            , on "click" (Decode.map2 ClickedScene (Decode.field "clientX" Decode.float) (Decode.field "clientY" Decode.float))
            ]
            (List.map (viewParallaxLayer imageUrl sheet) visibleLayers
                ++ List.map (viewObject imageUrl sheet) scene.objects
                ++ ambientLightOverlay
                ++ walkboxesOverlay
                ++ lightsOverlay
                ++ selectedMarkers
            )
        ]


{-| A CSS stand-in for the real game's WebGL ambient tint -- confirmed
matching blend math against `Engine.Scene`'s layer fragment shader
(`texColor.rgb * ambientColor`, alpha untouched,
`ambientVec3` dropping the ambient color's own alpha): `mix-blend-mode:
multiply` against a solid, fully-opaque overlay is the direct CSS
equivalent of that same per-channel multiply, so this reuses
`Color.Extra.toString`'s existing hex output and just drops its trailing alpha
pair rather than growing a separate RGB-formatting helper.

A full-bleed, `pointer-events: none` overlay (so clicks/hover still reach
the scene underneath), z-indexed above every layer/object (`zIndexFor`'s
own scheme tops out at `10002`) but below the selection markers'
`999999` -- a marker's own deliberately bright, fixed color is meant to
stay legible against the scene's tint, not be darkened by it too.

-}
viewAmbientLightOverlay : Scene -> Html msg
viewAmbientLightOverlay scene =
    div
        [ style "position" "absolute"
        , style "left" "0"
        , style "top" "0"
        , style "width" (px scene.size.x)
        , style "height" (px scene.size.y)
        , style "z-index" "500000"
        , style "background-color" (String.left 7 (Color.Extra.toString scene.lighting.ambient))
        , style "mix-blend-mode" "multiply"
        , style "pointer-events" "none"
        ]
        []


{-| Every scene light as outlines, to check the data against the art before
the game renders any light: the outer radius solid and the inner one
dashed, in the light's own color; a cross and its `id` at its
position; its clipping rect, when it has one, dashed. Outlines only, no
glow -- the falloff between the two radii isn't known yet (see
`design/Lighting.md`), so a filled gradient would present a guess as
data. Each shape is drawn twice, a dark wider stroke under the colored
one, so dark-colored lights stay visible on dark art.

Positions are the converted, top-down ones (`Engine.Lighting.Light`), in
scene pixels like every other marker here; the clipping rect is relative
to the light's position, like an object's hotspot to the object's. Sits
above the ambient overlay (so it isn't tinted) and below the selected
object's markers.

-}
viewLightsOverlay : Scene -> Html msg
viewLightsOverlay scene =
    let
        f =
            String.fromFloat

        outlined attributes shape =
            [ shape (SvgAttr.stroke "rgba(0, 0, 0, 0.7)" :: SvgAttr.strokeWidth "2" :: attributes) []
            , shape (SvgAttr.strokeWidth "1" :: attributes) []
            ]

        viewLight light =
            let
                color =
                    lightColor light.color

                common =
                    [ SvgAttr.fill "none", SvgAttr.stroke color ]

                circle radius dashed =
                    if radius > 0 then
                        outlined
                            (SvgAttr.cx (f light.position.x)
                                :: SvgAttr.cy (f light.position.y)
                                :: SvgAttr.r (f radius)
                                :: (if dashed then
                                        [ SvgAttr.strokeDasharray "3 2" ]

                                    else
                                        []
                                   )
                                ++ common
                            )
                            Svg.circle

                    else
                        []

                clipping =
                    case light.clipping of
                        Just rect ->
                            outlined
                                ([ SvgAttr.x (f (light.position.x + rect.x))
                                 , SvgAttr.y (f (light.position.y + rect.y))
                                 , SvgAttr.width (f rect.width)
                                 , SvgAttr.height (f rect.height)
                                 , SvgAttr.strokeDasharray "1 2"
                                 ]
                                    ++ common
                                )
                                Svg.rect

                        Nothing ->
                            []

                cross =
                    outlined
                        (SvgAttr.d
                            ("M" ++ f (light.position.x - 3) ++ " " ++ f light.position.y ++ "h6M" ++ f light.position.x ++ " " ++ f (light.position.y - 3) ++ "v6")
                            :: common
                        )
                        Svg.path

                label =
                    Svg.text_
                        [ SvgAttr.x (f (light.position.x + 4))
                        , SvgAttr.y (f (light.position.y - 4))
                        , SvgAttr.fill color
                        , SvgAttr.stroke "rgba(0, 0, 0, 0.7)"
                        , SvgAttr.strokeWidth "2"
                        , style "paint-order" "stroke"
                        , SvgAttr.fontSize "8"
                        , SvgAttr.fontFamily "sans-serif"
                        ]
                        [ Svg.text (String.fromInt light.id) ]
            in
            circle light.outerRadius False ++ circle light.innerRadius True ++ clipping ++ cross ++ [ label ]
    in
    Svg.svg
        [ SvgAttr.width (f scene.size.x)
        , SvgAttr.height (f scene.size.y)
        , SvgAttr.viewBox ("0 0 " ++ f scene.size.x ++ " " ++ f scene.size.y)
        , style "position" "absolute"
        , style "left" "0"
        , style "top" "0"
        , style "z-index" "999998"
        , style "pointer-events" "none"
        , style "overflow" "visible"
        ]
        (List.concatMap viewLight scene.lighting.lights)


{-| Every walkbox, drawn the way the game's debug overlay draws them
(`Engine.Ui.DebugOverlay`): a lime outline over a faint green fill.
All of them, including named ones a script could hide, since the
studio runs no scripts. Polygons are in scene pixels, like every other
marker here. Sits above the ambient overlay (so it isn't tinted) and
below the lights and the selected object's markers.
-}
viewWalkboxesOverlay : Scene -> Html msg
viewWalkboxesOverlay scene =
    let
        f =
            String.fromFloat

        pointsAttr points =
            points
                |> List.map (\p -> f p.x ++ "," ++ f p.y)
                |> String.join " "
    in
    Svg.svg
        [ SvgAttr.width (f scene.size.x)
        , SvgAttr.height (f scene.size.y)
        , SvgAttr.viewBox ("0 0 " ++ f scene.size.x ++ " " ++ f scene.size.y)
        , style "position" "absolute"
        , style "left" "0"
        , style "top" "0"
        , style "z-index" "999997"
        , style "pointer-events" "none"
        , style "overflow" "visible"
        ]
        (List.map
            (\walkbox ->
                Svg.polygon
                    [ SvgAttr.points (pointsAttr walkbox.polygon)
                    , SvgAttr.fill "rgba(0, 255, 0, 0.08)"
                    , SvgAttr.stroke "lime"
                    , SvgAttr.strokeWidth "1"
                    ]
                    []
            )
            scene.walkboxes
        )


{-| Every layer a scene renders, background included, in back-to-front
draw order -- the background is just another layer (see this module's
own doc for why `parallax = 1`/`zOrder = 0` is the real engine's own
convention, not an arbitrary choice), always first here before
sorting since it's always the back-most. Shared between `viewScene`
(which may further filter this down by `hiddenLayerZOrders`) and the
inspector's own layer list (`viewLayersSection`), which shows every
layer regardless of visibility.
-}
allSceneLayers : Scene -> List LayerEntry
allSceneLayers scene =
    LayerEntry scene.background (Vector2.vec2 1 1) 0
        :: scene.layers
        |> List.sortBy .zOrder


{-| One layer (or the background, see `viewScene`) -- its (possibly
several, see this module's own doc) tiles laid out left-to-right from
the scene's origin, shifted as a whole by `-cameraX * parallax`.
-}
viewParallaxLayer : String -> SpriteSheet -> LayerEntry -> Html msg
viewParallaxLayer imageUrl sheet layer =
    div
        [ style "position" "absolute"
        , style "left" "0"
        , style "top" "0"
        , style "z-index" (zIndexFor layer.zOrder)
        , style "transform" ("translateX(" ++ px (-cameraX * layer.parallax.x) ++ ")")
        ]
        (viewTiles imageUrl sheet layer.names)


{-| Lays out a layer's frame names left-to-right: tile _N_'s canvas
starts at the sum of every earlier tile's own `sourceSize.width` --
see this module's own doc for why that's the right accumulation basis
(not the possibly-trimmed `frame`'s own width). A name that doesn't
resolve to a real frame is skipped rather than breaking the whole
layer's layout.
-}
viewTiles : String -> SpriteSheet -> List String -> List (Html msg)
viewTiles imageUrl sheet names =
    let
        step : String -> ( Float, List (Html msg) ) -> ( Float, List (Html msg) )
        step name ( tileX, tiles ) =
            case SpriteSheet.frame name sheet of
                Nothing ->
                    ( tileX, tiles )

                Just geometry ->
                    ( tileX + geometry.sourceSize.x
                    , tiles
                        ++ [ div
                                [ style "position" "absolute"
                                , style "left" (px tileX)
                                , style "top" "0"
                                ]
                                [ viewFrame [] imageUrl geometry ]
                           ]
                    )
    in
    List.foldl step ( 0, [] ) names |> Tuple.second


{-| One object, if it has anything to show -- see this module's own doc
for why only `Default`/`Prop` objects with a first frame to resolve
render anything at all, and why `position` anchors the sprite's
_center_ rather than its top-left. Selection itself is resolved elsewhere
(see `smallestObjectAt`'s own doc for why this div has no `onClick` of its
own).
-}
viewObject : String -> SpriteSheet -> ObjectEntry -> Html Msg
viewObject imageUrl sheet object =
    case renderableFrame sheet object of
        Nothing ->
            text ""

        Just ( zOrder, geometry ) ->
            div
                [ style "position" "absolute"
                , style "left" (px (object.position.x - geometry.sourceSize.x / 2))
                , style "top" (px (object.position.y - geometry.sourceSize.y / 2))
                , style "z-index" (objectZIndexFor zOrder)
                ]
                [ viewFrame
                    [ style "cursor" "pointer" ]
                    imageUrl
                    geometry
                ]


{-| **No Y-flip happens in this module anymore.** `object.position`/
`.hotspot`/`.usePosition` used to be authored "floor-up" (height above
the floor, not plain top-down scene/CSS-space Y) -- this module used to
flip all three itself, at render time (`objectPositionY`'s own
`roomHeight - y`, plus a further `+ height` adjustment for `hotspot`
specifically, confirmed at the time against the real Wimpy editor's own
`wallClock` numbers). `scripts/convert_wimpy.py` now bakes all of that
in once, at conversion time (the same engine-side flip `Engine.Actor.
sceneObject`/`Engine.Scene.objectPositionY` used to also duplicate at
runtime, before this same change removed those too -- see this feature's
own plan doc, "Normalize Y-coordinates at the source for every remaining
game entity") -- so `object.position.y` is already plain top-down CSS Y,
and `hotspot`/`usePosition`'s own local `y` offsets are already plain
additive (`object.position.y + localY` lands exactly on the real point,
no further flip or `+ height` adjustment needed). `offset`/`sourceSize`
(a frame's own trim geometry within its atlas canvas) stay plain
image-space Y-down throughout, unaffected by any of this either way.
-}
localYToCssY : ObjectEntry -> Float -> Float
localYToCssY object localY =
    object.position.y + localY


{-| Debug overlays mirroring what the real Wimpy editor shows when an
object is selected: a yellow `hotspot` outline and one combined red
`usePosition`/`useDirection` marker -- a crosshair, with (when there's
a direction to show) a small triangular arrowhead grafted onto the tip
of whichever arm that direction points along, e.g. `Back`:

      ^
      |
    -─┬-
      |

rather than a separate icon overlapping the crosshair -- which is
exactly the "messy when they overlap" problem this replaces (see this
same function's own earlier, since-reverted attempt). Always shown for
now -- kept as small, separately-callable pieces (`viewHotspotMarker`,
`viewUsePositionMarker`) specifically so gating each one behind its own
on/off toggle later is a small, local change, not a restructure.

-}
viewObjectMarkers : ObjectEntry -> List (Html msg)
viewObjectMarkers object =
    (object.hotspot
        |> Maybe.map (viewHotspotMarker object >> List.singleton)
        |> Maybe.withDefault []
    )
        ++ viewUsePositionMarker object


{-| `hotspot`'s local rect, positioned via the same plain "add the local
offset" arithmetic `viewObject`'s own doc already established (no flip
needed anymore -- see `localYToCssY`'s own doc) -- `box-sizing:
border-box` (unlike `AnimationStudio`'s composited-character border) is
the right choice here specifically _because_ this rect's whole job is to
mark an exact, already-known boundary, not surround separately-sized
content, so the border has to draw _inside_ `width`/`height`, not add to
them.
-}
viewHotspotMarker : ObjectEntry -> Rect -> Html msg
viewHotspotMarker object hotspot =
    div
        [ style "position" "absolute"
        , style "left" (px (object.position.x + hotspot.x))
        , style "top" (px (localYToCssY object hotspot.y))
        , style "width" (px hotspot.width)
        , style "height" (px hotspot.height)
        , style "box-sizing" "border-box"
        , style "border" "1px solid yellow"
        , style "z-index" "999999"
        , style "pointer-events" "none"
        ]
        []


{-| The crosshair/arrowhead icon's own on-screen size (scene pixels,
same as every other marker here, so it scales naturally with `zoom`
alongside the objects it annotates) -- also its SVG `viewBox` size
1-for-1, so every coordinate inside `viewUsePositionIcon` is already in
scene pixels, no separate scale factor to track.
-}
crosshairIconSize : Float
crosshairIconSize =
    16


{-| Nothing to show at all when an object has _neither_ `usePosition`
nor `useDirection` (every real `Prop`) -- otherwise one crosshair icon,
anchored at `usePosition` when there is one, or (true of every real
`Spot`, which is nothing _but_ a walk-to position + facing, confirmed
against `Engine.Scene`'s own field-shape table) at the object's own
position instead, the only sensible reference point left.
-}
viewUsePositionMarker : ObjectEntry -> List (Html msg)
viewUsePositionMarker object =
    case ( object.usePosition, object.useDirection ) of
        ( Nothing, Nothing ) ->
            []

        ( maybeUsePosition, direction ) ->
            let
                ( x, y ) =
                    case maybeUsePosition of
                        Just usePosition ->
                            usePositionCss object usePosition

                        Nothing ->
                            ( object.position.x, object.position.y )
            in
            [ viewUsePositionIcon x y direction ]


usePositionCss : ObjectEntry -> Vec2 -> ( Float, Float )
usePositionCss object usePosition =
    ( object.position.x + usePosition.x, localYToCssY object usePosition.y )


{-| One crosshair, drawn once as plain SVG lines (a horizontal arm, a
vertical arm) plus one arrowhead triangle fixed to the _top_ of the
vertical arm -- then the whole icon is rotated as a single rigid shape
to point that arrowhead the right way, rather than deciding
per-direction which of four arms gets its own separately-positioned
arrowhead (an earlier version of this did exactly that, and the
crosshair's own arms and the arrowhead ended up overlapping messily
right where they met). `Back` needs no rotation (arrow already points
up); `Right`/`Front`/`Left` are `90`/`180`/`270` degrees clockwise from
there -- matching the real Wimpy editor's own on-canvas convention
(confirmed live: selecting `wallClock`, whose `useDirection` is `Back`,
shows an upward-pointing indicator at its use position). No `direction`
at all (no real data has a `usePosition` without one, but nothing rules
it out) just omits the arrowhead, leaving a plain crosshair.
-}
viewUsePositionIcon : Float -> Float -> Maybe Direction -> Html msg
viewUsePositionIcon x y direction =
    Svg.svg
        [ SvgAttr.viewBox ("0 0 " ++ String.fromFloat crosshairIconSize ++ " " ++ String.fromFloat crosshairIconSize)
        , SvgAttr.width (String.fromFloat crosshairIconSize)
        , SvgAttr.height (String.fromFloat crosshairIconSize)
        , style "position" "absolute"
        , style "left" (px (x - crosshairIconSize / 2))
        , style "top" (px (y - crosshairIconSize / 2))
        , style "transform" ("rotate(" ++ String.fromFloat (Maybe.withDefault 0 (Maybe.map directionRotation direction)) ++ "deg)")
        , style "z-index" "999999"
        , style "pointer-events" "none"
        ]
        (Svg.line [ SvgAttr.x1 "1", SvgAttr.y1 "8", SvgAttr.x2 "15", SvgAttr.y2 "8", SvgAttr.stroke "red", SvgAttr.strokeWidth "1.5" ] []
            :: Svg.line [ SvgAttr.x1 "8", SvgAttr.y1 "15", SvgAttr.x2 "8", SvgAttr.y2 "1", SvgAttr.stroke "red", SvgAttr.strokeWidth "1.5" ] []
            :: (direction
                    |> Maybe.map (\_ -> Svg.polygon [ SvgAttr.points "8,1 5,5.5 11,5.5", SvgAttr.fill "red" ] [])
                    |> Maybe.map List.singleton
                    |> Maybe.withDefault []
               )
        )


directionRotation : Direction -> Float
directionRotation direction =
    case direction of
        Back ->
            0

        Right ->
            90

        Front ->
            180

        Left ->
            270


{-| **The whole scene -- layers and objects alike -- sits on one shared
depth scale where a _lower_ `zOrder` always means closer to camera**,
confirmed directly against the real Wimpy editor (not `engines/twp`,
which was the wrong place to look for this) and, for objects
specifically, against real gameplay footage (see `objectZIndexFor`'s
own doc). `layers` only ever use five fixed slots on that scale
(`-2`/`-1` foreground, `0` background, `1`/`2` hills/sky) while
`objects` use a much larger, densely-packed positive range (`44`-`191`
across the three real scenes converted so far) for fine-grained
relative depth among themselves and the scene's own furniture -- two
very different-looking ranges, but the same direction throughout.

CSS `z-index` runs the _opposite_ way (_higher_ paints on top), so
every `zOrder` gets negated before becoming a `z-index` -- this
function handles that for layers; `objectZIndexFor` (nearby) does the
equivalent for objects, offset so the two ranges interleave correctly
rather than colliding: layers land in `-2..2`, objects in roughly
`3445..5024` (`5000 - zOrder`, see that function's own doc), comfortably
between `background`/`hills`/`sky`'s low end and `near_foreground`/
`mid_foreground`'s deliberately huge high end (`10000 - zOrder`, only
ever `-1`/`-2` in practice) -- confirmed live: `near_foreground`'s own
pillar sprite in `Diner` correctly hides the `radio` object standing
behind it, which a plain `-zOrder` (giving just `1`/`2`) was too small
to ever achieve against any real object's `44`+.

-}
zIndexFor : Int -> String
zIndexFor zOrder =
    if zOrder < 0 then
        -- Foreground layers only ever use -1/-2 (see this module's own
        -- doc on the real, fixed five-slot layer range) -- offsetting
        -- by a constant well above any real object zOrder keeps
        -- `near_foreground` (-2) in front of `mid_foreground` (-1),
        -- and both safely in front of every object.
        String.fromInt (10000 - zOrder)

    else
        String.fromInt -zOrder


{-| **Objects negate their own `zOrder` too, offset to land strictly
between the background-side and foreground-side layers** -- confirmed
against real, visible evidence in `Diner`: its four `hotDog*` objects
(`zOrder` `61`-`64`) sit on the grill _inside_ the `kitchen` order
window (`kitchen`'s own `zOrder = 74`) -- real gameplay footage shows
them clearly cooking and visible through that window, not hidden behind
its backdrop, which only holds if the smaller-`zOrder` `hotDog*` render
_in front of_ the larger-`zOrder` `kitchen`, the same "lower is closer"
direction `zIndexFor` already established for layers.

Leaving objects un-negated (an earlier version of this code) happened
to look right for the one pair checked at the time (`wallClock`/
`bankRope` sitting above `background`) purely because that pair never
overlapped with a higher-`zOrder` object needing to occlude a
lower-`zOrder` one -- `Diner`'s tightly-clustered counter/kitchen/lamp
objects finally exposed it. Plain negation alone would send every
object deeply negative (`-44` to `-191`), hiding all of them behind
`background`'s `z-index: 0` -- the exact failure that motivated leaving
objects un-negated in the first place. Offsetting by a constant safely
above the largest real object `zOrder` (`1555` in the BookStore) and
safely below `near_foreground`/`mid_foreground`'s own huge offset
(`10000`+) fixes both problems at once: `5000 - zOrder`, the game's own
`Engine.Actor.objectZOrder`, keeps every object above
`background`/`hills`/`sky`, below both foreground layers, and correctly
ordered against each other.

-}
objectZIndexFor : Int -> String
objectZIndexFor zOrder =
    String.fromInt (5000 - zOrder)


{-| An object's `zOrder` and its first animation's first frame's
geometry, only when every step actually resolves to something real:
gates out `Trigger`/`Spot` (no `zOrder`, see this module's own doc),
objects with no `animations` at all (nothing to show), and any
animation with an empty `frames` list or a frame name the sheet doesn't
actually have (both real, if rare, possibilities: DeloresDev's `"null"`
placeholder frame, and a few frames missing from its art).
-}
renderableFrame : SpriteSheet -> ObjectEntry -> Maybe ( Int, FrameGeometry )
renderableFrame sheet object =
    case ( object.zOrder, List.head object.animations |> Maybe.andThen firstFrame ) of
        ( Just zOrder, Just frameName ) ->
            SpriteSheet.frame frameName sheet |> Maybe.map (\geometry -> ( zOrder, geometry ))

        _ ->
            Nothing


{-| An object animation's first frame: a scene object's animations are
always `Frames`.
-}
firstFrame : Animation -> Maybe String
firstFrame animation =
    case animation.content of
        Frames frames ->
            List.head frames

        Layers _ ->
            Nothing


{-| Which object a click lands on, if any -- picking the _smallest_
(by area) of every object whose own rendered bounding box contains the
point, rather than whichever one the browser's own DOM hit-testing
would have picked (the topmost by `z-index`, i.e. `zOrder`).

That's a deliberate fix, not the original design: `viewObject` used to
carry its own `onClick`, relying on the browser to decide which
element a click actually lands on -- but a big prop's sprite frequently
has plenty of fully-transparent space _within_ its own rectangular
bounding box (the box is never trimmed tighter than the visible pixels
warrant, but it's still a rectangle, not the sprite's real silhouette),
and that whole box intercepts clicks regardless, even where nothing is
actually drawn. A big `zOrder` prop sitting in front of a small object
would then always win, even when the click was clearly meant for the
smaller one underneath. Resolving hit-testing here instead -- against
the same geometry every object is already drawn from, entirely
independent of DOM stacking order -- sidesteps that: the _smaller_
candidate wins, on the reasoning that a small object fully containing
the point is a more specific, more likely-intended target than a big
one that merely happens to also span that area.

Still not pixel-perfect, and this is where that residual gap actually
bites: `Prop` objects are excluded from consideration entirely, not
just deprioritized. Some real `Prop` sprites (`aStreetStreetLamps`'s
`streetlights` frame, e.g., 1424×156 -- nearly the scene's own width)
are mostly-transparent decoration atlas frames spanning huge swaths of
the scene, and a click anywhere inside that empty space still counted
as "contains the point" with no smaller candidate to lose to,
resolving to that decoration instead of whatever the click actually
looked like it landed on. Rather than chase true per-pixel alpha
hit-testing (would need loading the atlas into a canvas, a real,
separate feature) for a kind that's only decoration, never clickable
in the game (see `Engine.Scene.ObjectKind`), and therefore not something
this tool's selection needs to reach at all, `Prop` is dropped from the
candidate list up front. `Default` is
the kind that actually matters here -- it's the one with a real,
clickable `hotspot` in the live game.

-}
smallestObjectAt : Float -> Float -> Scene -> SpriteSheet -> Maybe String
smallestObjectAt sceneX sceneY scene sheet =
    scene.objects
        |> List.filter (\object -> object.kind == Default)
        |> List.filterMap (objectHitRect sheet)
        |> List.filter (\rect -> hitRectContains rect sceneX sceneY)
        |> List.Extra.minimumBy (\rect -> rect.width * rect.height)
        |> Maybe.map .name


{-| An object's real, on-screen bounding box in scene-space pixels --
`object.position`'s own anchor (see `viewObject`'s own doc for why it's
the _center_ of `sourceSize`), shifted by the resolved frame's trim
`offset`, sized to the trimmed `frame` itself. The same geometry
`viewObject` draws from, computed independently here rather than
shared with it, since the view's own nested "canvas, then trim" divs
exist for rendering reasons that don't need to constrain how this
number gets computed.
-}
objectHitRect : SpriteSheet -> ObjectEntry -> Maybe { name : String, left : Float, top : Float, width : Float, height : Float }
objectHitRect sheet object =
    renderableFrame sheet object
        |> Maybe.map
            (\( _, geometry ) ->
                { name = object.name
                , left = object.position.x - geometry.sourceSize.x / 2 + geometry.offset.x
                , top = object.position.y - geometry.sourceSize.y / 2 + geometry.offset.y
                , width = geometry.frame.width
                , height = geometry.frame.height
                }
            )


hitRectContains : { a | left : Float, top : Float, width : Float, height : Float } -> Float -> Float -> Bool
hitRectContains rect x y =
    x >= rect.left && x <= rect.left + rect.width && y >= rect.top && y <= rect.top + rect.height


{-| A named frame cropped from the atlas image via plain CSS
`background-position`, positioned at `offset` -- identical to
`AnimationStudio`'s own `viewLayer`, kept as its own small copy here
rather than shared, since the two tools' view code has no other reason
to depend on each other.

`extraAttrs` lets `viewObject` attach its `cursor` directly to _this_ div
rather than the canvas-anchor wrapper around it.

-}
viewFrame : List (Html.Attribute msg) -> String -> FrameGeometry -> Html msg
viewFrame extraAttrs imageUrl geometry =
    div
        ([ style "position" "absolute"
         , style "left" (px geometry.offset.x)
         , style "top" (px geometry.offset.y)
         , style "width" (px geometry.frame.width)
         , style "height" (px geometry.frame.height)
         , style "background-image" ("url(\"" ++ imageUrl ++ "\")")
         , style "background-repeat" "no-repeat"
         , style "background-position" (px -geometry.frame.x ++ " " ++ px -geometry.frame.y)
         ]
            ++ extraAttrs
        )
        []


px : Float -> String
px value =
    String.fromFloat value ++ "px"
