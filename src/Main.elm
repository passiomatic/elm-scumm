port module Main exposing (main)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Browser
import Browser.Dom
import Browser.Events as E
import Color exposing (Color)
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, SceneId, VerbId, WorldChange(..))
import Engine.Actor as Actor
import Engine.Animation as Animation exposing (Animation)
import Engine.Assets as Assets exposing (LoadStatus)
import Engine.Boot as Boot
import Engine.Direction as Direction exposing (Direction(..))
import Engine.Geometry as Geometry exposing (Rect)
import Engine.Inventory as Inventory
import Engine.Load as Load
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (Scene)
import Engine.SpriteSheet as SpriteSheet exposing (SpriteSheet)
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Engine.Viewport as Viewport exposing (Viewport)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events.Extra.Mouse as Mouse exposing (Button(..), Event, EventOptions)
import Http
import Hud
import List.Extra as List
import List.Zipper as Zipper exposing (Zipper)
import Manifest
import Math.Matrix4 as Mat4 exposing (Mat4)
import Random
import Set exposing (Set)
import Svg
import Svg.Attributes as SvgA
import Task
import Time exposing (Posix)
import Verb
import WebGL
import WebGL.Texture as GLTexture
import Zak.Helpers
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (Env, LogLevel(..), RuntimeError(..), State, Value(..))


{-| Fallback logical room height (room-space px), used only while a room's
`SceneAssets` haven't loaded yet -- every other room uses its own
authored `Scene.size.y` instead (`canvasHeightFor`). No real room lacks a
`Scene` today (`TestRoom`/`TestRoom2`, the last ones that did, were
removed once Diner became this project's own dev/test room) -- kept as a
structural fallback, not dead code, matching `Scene.make`'s own default
size.
-}
defaultCanvasHeight : Float
defaultCanvasHeight =
    192


{-| Fallback pixel scaling factor, same reasoning as `defaultCanvasHeight`
-- every other room uses its own authored `Scene.roomScale` instead
(`sceneScalingFor`). Replaces the old hardcoded `sceneScaling = 4`
constant, which was silently wrong for any room whose real `roomScale`
isn't 4 (`MainStreet.json`/`AStreet.json` are both 3).
-}
defaultSceneScaling : Float
defaultSceneScaling =
    4


{-| A reasonable placeholder for `windowWidth` before the real one
arrives (`GotWindowWidth`, fired from `Browser.Dom.getViewport` at
`init`) -- that's a genuine `Task`, not instant, so the very first render
or two could otherwise use `0`. Matches the old fixed total canvas width
(`260 * 4`) so nothing looks more broken than today's static layout did,
for the brief moment before the real width lands.
-}
defaultWindowWidth : Float
defaultWindowWidth =
    1040


{-| The current room's own authored `roomScale` if its `Scene` has
loaded, `defaultSceneScaling` otherwise.
-}
sceneScalingFor : Maybe SceneAssets -> Float
sceneScalingFor maybeAssets =
    maybeAssets
        |> Maybe.map (\assets -> toFloat assets.scene.roomScale)
        |> Maybe.withDefault defaultSceneScaling


{-| The current room's own authored height (`Scene.size.y`) if
loaded, `defaultCanvasHeight` otherwise -- the camera window always
shows a room's _full_ height (no vertical letterboxing/panning), so this
is also literally the logical window height passed to `Viewport`.
-}
canvasHeightFor : Maybe SceneAssets -> Float
canvasHeightFor maybeAssets =
    maybeAssets
        |> Maybe.map (\assets -> assets.scene.size.y)
        |> Maybe.withDefault defaultCanvasHeight


{-| The camera window's logical width: however many room-space pixels
actually fit at the current `windowWidth`/`scaling` -- this is what makes
the rendered canvas span the page's full width instead of a fixed size.
If the room itself is narrower than this, `Viewport.maxDelta`'s own
clamping means no panning happens (the whole room just fits); if it's
wider, `Viewport` pans exactly as it already does today.
-}
canvasWidthFor : Float -> Float -> Float
canvasWidthFor windowWidth scaling =
    windowWidth / scaling


type alias PlayingModel =
    { hoverText : String

    -- The current actor's inventory row, laid out on screen -- re-read
    -- from Zak every frame (`refreshInventory`).
    , inventory : List Inventory.Slot
    , rooms : Zipper Scene
    , actors : Dict ActorId Actor

    {- The live "who is the player controlling right now" selection --
       `Nothing` until `Boot.zak`'s own `main()` calls `Actor.select`
       (matching the real reference's own `selectedActor <- null` default,
       `Globals.dinky:25`), replacing what used to be a hardcoded
       `Engine.Actor.heroId` constant. Populated by `applyChangesHelp`'s
       own `SelectActor` branch, the same boot-changes pipeline `CreateActor`
       already goes through.
    -}
    , currentActorId : Maybe ActorId

    -- , signals : Set SignalId
    , pendingChanges : List WorldChange
    , lastFrameTime : Posix
    , viewport : Viewport
    , windowWidth : Float
    , hud : Rect
    , fx : SceneFx
    , zakEnv : Env
    , zakState : State

    -- Rendering assets for every room/costume in `Manifest`, all loaded
    -- upfront (see `LoadingModel`) before `Playing` is ever reached --
    -- `scenes` is keyed by the room's name (its asset key, not its
    -- engine id) and `costumeAnimations` by costume name (a rig's
    -- animation list is inherently costume-specific, e.g.
    -- `"DeloresAnimation"`) -- but `spriteSheets`/`glTextures` are keyed
    -- by *sheet name* (`Scene.sheet` / a costume's own
    -- `(List.head animations).sheet`) and shared between the two: a
    -- `SpriteSheet`/`Texture` is identified by its own sheet, not by
    -- whichever room or costume happens to reference it, and real sheet
    -- names never collide across the two uses (no room named
    -- `"Delores"`, no costume sheet named `"Diner"`). Split into separate
    -- dicts (rather than one `Dict String (LoadStatus SceneAssets)`)
    -- because `sceneAssetsFor`/`costumeAssetsFor` only ever learn a
    -- sheet's own name once its `Scene`/`Animation` has decoded --
    -- combined with `Assets.map2` on lookup instead of stored pre-joined.
    , scenes : Dict String (LoadStatus Scene)
    , costumeAnimations : Dict String (LoadStatus (List Animation))
    , spriteSheets : Dict String (LoadStatus SpriteSheet)
    , glTextures : Dict String (LoadStatus GLTexture.Texture)

    -- Every room's layer meshes, built once in `initPlaying` (see
    -- `Engine.Scene.layerMeshes`) -- kept here, not rebuilt in `view`,
    -- so each mesh keeps its JS identity and its GPU buffers stay cached.
    , sceneLayerMeshes : Dict String (List Scene.LayerMesh)
    }


{-| A room's full renderable bundle -- `Engine.Scene`'s `entitiesBehindActors`/
`entitiesInFrontOfActors` need the decoded geometry, its matching sprite
sheet's frame data, and the loaded WebGL texture those frames crop from,
all three together. `layerMeshes` is the prebuilt geometry for the
scene's own layers (`sceneLayerMeshes`).
-}
type alias SceneAssets =
    { scene : Scene
    , spriteSheet : SpriteSheet
    , texture : GLTexture.Texture
    , layerMeshes : List Scene.LayerMesh
    }


{-| Looks up a room's `SceneAssets`: `Loaded` only once the `Scene`
itself is `Loaded` _and_ the `SpriteSheet`/`Texture` its own `sheet`
names have landed too, `Failed` if any of the three has, `Loading`
otherwise (including a room nothing has requested yet, via `Dict.get`'s
`Nothing` -> `NotAsked` default). Has to branch on `scenes` explicitly
(rather than just chaining `Assets.map2` three times) because
`spriteSheets`/`glTextures` are keyed by _sheet name_, which isn't even
known until the `Scene` itself has decoded.
-}
sceneAssetsFor : String -> PlayingModel -> LoadStatus SceneAssets
sceneAssetsFor roomId model =
    case Dict.get roomId model.scenes |> Maybe.withDefault Assets.NotAsked of
        Assets.Loaded scene ->
            Assets.map2
                (\spriteSheet texture ->
                    SceneAssets scene spriteSheet texture (Dict.get roomId model.sceneLayerMeshes |> Maybe.withDefault [])
                )
                (Dict.get scene.sheet model.spriteSheets |> Maybe.withDefault Assets.NotAsked)
                (Dict.get scene.sheet model.glTextures |> Maybe.withDefault Assets.NotAsked)

        Assets.NotAsked ->
            Assets.NotAsked

        Assets.Loading ->
            Assets.Loading

        Assets.Failed message ->
            Assets.Failed message


{-| `sceneAssetsFor`, collapsed to a `Maybe` -- `Just` only once `Loaded`
(a room still loading, failed, never requested at all, or with no real
`Scene` at all -- all become `Nothing` alike). What `sceneView`'s WebGL
branch and `resizeViewportAndHud` both actually want: "is there a real
scene to render/size against right now, yes or no."
-}
loadedSceneAssets : String -> PlayingModel -> Maybe SceneAssets
loadedSceneAssets roomId model =
    case sceneAssetsFor roomId model of
        Assets.Loaded assets ->
            Just assets

        _ ->
            Nothing


{-| Same shape as `sceneAssetsFor`, one level out: a costume's own
animation list names its `sheet` (`(List.head animations).sheet`, once
`costumeAnimations` has decoded), and from there it's the exact same
sheet-keyed `spriteSheets`/`glTextures` lookup -- literally the same two
dicts a `Scene` looks its own sheet up in, per this module's own
"share the SpriteSheet/Texture dicts" design.
-}
costumeAssetsFor : String -> PlayingModel -> LoadStatus Actor.CostumeAssets
costumeAssetsFor name model =
    case Dict.get name model.costumeAnimations |> Maybe.withDefault Assets.NotAsked of
        Assets.Loaded animations ->
            case List.head animations |> Maybe.map .sheet of
                Just sheet ->
                    Assets.map2 (Actor.CostumeAssets animations)
                        (Dict.get sheet model.spriteSheets |> Maybe.withDefault Assets.NotAsked)
                        (Dict.get sheet model.glTextures |> Maybe.withDefault Assets.NotAsked)

                Nothing ->
                    Assets.Failed "costume has no animations, can't resolve its sheet"

        Assets.NotAsked ->
            Assets.NotAsked

        Assets.Loading ->
            Assets.Loading

        Assets.Failed message ->
            Assets.Failed message


{-| `costumeAssetsFor`, collapsed to a `Maybe` -- same reasoning as
`loadedSceneAssets`.
-}
loadedCostumeAssets : String -> PlayingModel -> Maybe Actor.CostumeAssets
loadedCostumeAssets name model =
    case costumeAssetsFor name model of
        Assets.Loaded assets ->
            Just assets

        _ ->
            Nothing


{-| An actor's own rendered size (pixels) -- `vec2 0 0` for an actor with
no costume (or whose costume hasn't loaded yet), which makes
`Engine.Actor`'s anchor math a no-op, same as before the anchor existed.
Named around the actor, not the costume lookup that happens to resolve
it, since that's the concept every caller (`Actor.walkTo`/`placeIntoRoom`/
`absAnchor`/`isCloseTo`) actually cares about.
-}
actorSize : PlayingModel -> Actor -> Vec2
actorSize model actor =
    Actor.costumeName model.zakState actor
        |> Maybe.andThen (\name -> loadedCostumeAssets name model)
        |> Maybe.andThen (\assets -> SpriteSheet.sourceSize assets.spriteSheet)
        |> Maybe.withDefault (Vector2.vec2 0 0)


-- Every rendering asset (`scenes`/`spriteSheets`/`glTextures`/
-- `costumeAnimations`) is loaded upfront, in full, before `Playing` is
-- ever reached (see `Manifest.elm`/`LoadingModel`) -- so unlike the
-- lazy, discover-as-Zak-runs fetch cascade this used to be, nothing
-- here ever triggers a fetch mid-game any more.
-- `sceneAssetsFor`/`costumeAssetsFor` (above) are plain lookups against
-- already-`Loaded` dicts.


{-| Recomputes the camera window (`Viewport.resize`) and HUD bar geometry
(`Hud.init`) for the _current_ room against a new `windowWidth` -- fired
on every real window resize (`WindowResized`) and once more should
`GotWindowWidth`'s `Task` somehow resolve after `Playing` has already
started (a defensive case, not the expected path). Uses `Viewport.resize`
rather than `Viewport.init`: unlike a `ChangeRoom`, a resize must keep the
camera's existing `offset`/`mode` (still following the same actor from
wherever it currently is), only the window bounds themselves change.
-}
resizeViewportAndHud : Float -> PlayingModel -> PlayingModel
resizeViewportAndHud windowWidth model =
    let
        room =
            Zipper.current model.rooms

        scaling =
            sceneScalingFor (loadedSceneAssets room.name model)

        height =
            canvasHeightFor (loadedSceneAssets room.name model)

        width =
            canvasWidthFor windowWidth scaling
    in
    { model
        | windowWidth = windowWidth
        , viewport = Viewport.resize width height room.size.x room.size.y model.viewport
        , hud = Hud.init width height
    }


setFx : SceneFx -> PlayingModel -> PlayingModel
setFx fx model =
    { model | fx = fx }


type Model
    = Loading LoadingModel
    | Playing PlayingModel
    | BootFailed String


{-| Every real game asset (`Manifest.sources`/`.scenes`/`.spriteSheetData`/
`.textures`/`.costumes`) is fetched here, all at once, upfront -- unlike
the old lazy/discover-as-Zak-runs approach, nothing about which files are
needed is inferred from live Zak/actor state any more: `Manifest.elm`
(generated by `scripts/manifest.py` walking `Game/`) already lists every
real file that exists. `loaded` counts `*Received` messages so far, for a
simple "N / `Manifest.totalFiles`" progress display; `tryStartPlaying`
only actually starts the game once every one of the five dicts below is
fully `Loaded`.

No save data is fetched at boot -- `game/init.json` used to be (its every
entry was already stale: actor ids from the removed `TestRoom`, `"$Hero"`
predating the real `Delores` rename, `SaveGame.restore`'s own "unmatched
id survives untouched" semantics meant it never actually overrode
anything for a _live_ actor either) -- `Actor.objectActors` (scene
geometry) plus whatever `Engine.Boot.attachBehaviors` creates by running
Zak (real, scripted actors like Delores/Coroner -- see
`Engine.Natives.defineActor`'s own doc) together build every actor
`PlayingModel` starts with; there's no hand-authored `World.actors` list
at all anymore. `SaveGame.elm` itself stays, unused for now, real
scaffolding for a future actual save/load feature rather than removed
outright.
-}
type alias LoadingModel =
    { loaded : Int
    , sources : Dict String (LoadStatus String)
    , scenes : Dict String (LoadStatus Scene)
    , spriteSheetData : Dict String (LoadStatus SpriteSheet)
    , textures : Dict String (LoadStatus GLTexture.Texture)
    , costumes : Dict String (LoadStatus (List Animation))
    , windowWidth : Float
    , randomSeedMillis : Int
    }


{-| The room the game boots directly into -- matches `World.startupScript`'s
own `ChangeRoom Actor.heroId "MainStreetDoor"`. Also the key `Manifest.scenes`
must carry (`tryStartPlaying`/`startPlaying` fail loudly, via `BootFailed`,
if it doesn't).
-}
startingSceneName : String
startingSceneName =
    "Diner"


init : () -> ( Model, Cmd Msg )
init () =
    let
        assetUrl path =
            Manifest.baseFolder ++ "/" ++ path

        ( sources, sourcesCmd ) =
            Assets.startAll Manifest.sources
                (\key path -> Assets.fetchText (assetUrl path) (SourceReceived key))

        ( scenes, scenesCmd ) =
            Assets.startAll Manifest.scenes
                (\key path -> Assets.fetchJson (assetUrl path) Scene.codec (SceneReceived key))

        ( spriteSheetData, spriteSheetDataCmd ) =
            Assets.startAll Manifest.spriteSheetData
                (\key path -> Assets.fetchJson (assetUrl path) SpriteSheet.codec (SpriteSheetDataReceived key))

        ( textures, texturesCmd ) =
            Assets.startAll Manifest.textures
                (\key path -> Assets.fetchTexture (assetUrl path) (TextureReceived key))

        ( costumes, costumesCmd ) =
            Assets.startAll Manifest.costumes
                (\key path -> Assets.fetchJson (assetUrl path) Animation.codec (CostumeReceived key))
    in
    ( Loading
        { loaded = 0
        , sources = sources
        , scenes = scenes
        , spriteSheetData = spriteSheetData
        , textures = textures
        , costumes = costumes
        , windowWidth = defaultWindowWidth
        , randomSeedMillis = 0
        }
    , Cmd.batch
        [ getWindowWidth
        , Task.perform GotRandomSeed Time.now
        , sourcesCmd
        , scenesCmd
        , spriteSheetDataCmd
        , texturesCmd
        , costumesCmd
        ]
    )


{-| The real window width, read once at boot (`GotWindowWidth`) --
`defaultWindowWidth` covers the brief gap before this `Task` resolves.
Kept in sync afterward by the `WindowResized` subscription
(`Browser.Events.onResize`) instead, which reports resizes directly
without needing another `Task`.
-}
getWindowWidth : Cmd Msg
getWindowWidth =
    Task.perform (\{ viewport } -> GotWindowWidth viewport.width) Browser.Dom.getViewport


{-| Every manifest scene becomes a real `Zipper` member, re-focused onto
`startingScene` (so which room the game opens on is unchanged) -- replaces
the old `World.rooms`, which only ever built a `Zipper.singleton` of the
one starting scene, structurally unable to hold any other room even
though every other scene is now a fully-loaded asset by this point
(`Manifest`-driven loading, `LoadingModel`). `Bank` (a real asset with no
matching `.zak`/`define_scene`) rides along harmlessly -- it just never
gets Zak behavior attached, the same "structural presence, no hard
error" treatment any other unmatched entity already gets elsewhere in
this engine.

The `Maybe.withDefault` fallback is structurally unreachable, not a real
path: `Zipper.fromList` only returns `Nothing` for an empty list, but
`scenes` is always non-empty here (`startingScene` itself came from a
successful `Dict.get` on this exact same dict, in `startPlaying`).
The starting-room lookup only fails if no zipper member has that
name, but `startingScene` *is* one of `Dict.values scenes`, so it's
always a member of the zipper just built from that list. Kept only
because Elm requires a total function -- reusing `startingScene` itself
here (rather than inventing a placeholder identity) is deliberate: there
is no real case that reaches this branch to give an identity to.
-}
buildScenes : Scene -> Dict String Scene -> Zipper Scene
buildScenes startingScene scenes =
    Dict.values scenes
        |> Zipper.fromList
        |> Maybe.andThen (Scene.find startingScene.id)
        |> Maybe.withDefault (Zipper.singleton startingScene)


initPlaying : Float -> Scene -> Dict String Scene -> Dict String SpriteSheet -> Dict String GLTexture.Texture -> Dict String (List Animation) -> Dict String String -> PlayingModel
initPlaying windowWidth startingScene scenes spriteSheetData textures costumeAnimations sourceTexts =
    let
        ( zakEnv, zakState ) =
            Interpreter.initialWorld (Dict.union Natives.natives (Dict.union Actor.natives (Dict.union Scene.natives (Boot.natives sourceTexts))))

        -- A placeholder viewport only -- the initial `ChangeRoom`
        -- `startPlaying` builds once boot picks a `currentActorId` (the
        -- very first `pendingChanges` entry, processed on the first
        -- `AnimationFrame`) immediately re-inits this for real via
        -- `applyChangesHelp`'s `ChangeRoom` branch. Still worth getting
        -- right rather than reaching for `default*`: `startingScene` is
        -- already the real starting `Scene` right here, so there's no
        -- reason to flash the wrong aspect ratio for even one frame.
        scaling =
            toFloat startingScene.roomScale

        height =
            startingScene.size.y

        width =
            canvasWidthFor windowWidth scaling
    in
    { hoverText = ""
    , inventory = []
    , rooms = buildScenes startingScene scenes
    , actors = Dict.empty
    , currentActorId = Nothing

    -- , signals = Set.empty
    , pendingChanges = []
    , lastFrameTime = Time.millisToPosix 0
    , viewport = Viewport.init width height width height
    , windowWidth = windowWidth
    , hud = Hud.init width height
    , fx = SceneFx.none
    , zakEnv = zakEnv
    , zakState = zakState

    -- Every room/costume, not just the starting one, is already `Loaded`
    -- here -- `loading`'s own five dicts are the entirety of `Manifest`,
    -- so there's nothing left to fetch lazily once `Playing` starts. Kept
    -- as `LoadStatus`-wrapped dicts (rather than bare `Scene`/etc dicts)
    -- purely so `sceneAssetsFor`/`costumeAssetsFor`'s existing `Dict.get`
    -- + `Assets.map2` lookups don't need their own shape.
    , scenes = Dict.map (\_ scene -> Assets.Loaded scene) scenes
    , spriteSheets = Dict.map (\_ spriteSheet -> Assets.Loaded spriteSheet) spriteSheetData
    , costumeAnimations = Dict.map (\_ animations -> Assets.Loaded animations) costumeAnimations
    , glTextures = Dict.map (\_ texture -> Assets.Loaded texture) textures
    , sceneLayerMeshes =
        Dict.foldl
            (\sceneId scene meshes ->
                case ( Dict.get scene.sheet textures, Dict.get scene.sheet spriteSheetData ) of
                    ( Just texture, Just spriteSheet ) ->
                        Dict.insert sceneId (Scene.layerMeshes texture spriteSheet scene) meshes

                    _ ->
                        meshes
            )
            Dict.empty
            scenes
    }


type Msg
    = AnimationFrame Posix
    | MouseClicked Event
    | MouseMoved Event
    | SourceReceived String (Result Http.Error String)
    | SceneReceived String (Result Http.Error Scene)
    | SpriteSheetDataReceived String (Result Http.Error SpriteSheet)
    | TextureReceived String (Result GLTexture.Error GLTexture.Texture)
    | CostumeReceived String (Result Http.Error (List Animation))
    | GotWindowWidth Float
    | GotRandomSeed Posix
    | WindowResized Int Int


{-| Every drained `LogEntry` goes out as *one* ordered list per call, not
one call per entry: `Cmd.batch` doesn't promise same-order dispatch for
independently-mapped port calls, and in a real browser one-call-per-entry
came back in reverse order. `game.html` subscribes and iterates the list
in order, calling `console[entry.level](entry.message)`.
-}
port logToConsole : List { level : String, message : String } -> Cmd msg


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case model of
        Loading loading ->
            -- Also drained here: the boot transition (`Boot.zak`'s own
            -- `main()`) runs Zak and lands in `Playing` from this branch.
            loadingUpdate msg loading
                |> withConsoleLogs

        Playing model_ ->
            let
                ( newModel, newMsg ) =
                    playingUpdate msg model_
            in
            ( Playing newModel, newMsg )
                |> withConsoleLogs

        BootFailed _ ->
            ( model, Cmd.none )


{-| The game's one log drain: after every `update`, whatever the Zak side
queued in `zakState.pendingLogs` (a script's own `Debug.log*`, plus the
engine's own `logError`s) goes to the browser console, and the queue is
emptied -- without this, logs were silently lost *and* `pendingLogs`
grew for the whole session. Draining here, once, rather than next to
each of the many places `zakState` changes (clicks, ticks, `ChangeRoom`,
`callGlobal`, ...), means a new one can't forget to.
-}
withConsoleLogs : ( Model, Cmd Msg ) -> ( Model, Cmd Msg )
withConsoleLogs ( model, cmd ) =
    case model of
        Playing playing ->
            case Interpreter.drainLogs playing.zakState of
                ( [], _ ) ->
                    ( model, cmd )

                ( entries, zakState ) ->
                    ( Playing { playing | zakState = zakState }
                    , Cmd.batch [ cmd, logToConsole (List.map Zak.Helpers.toConsoleEntry entries) ]
                    )

        _ ->
            ( model, cmd )


{-| Queues an engine-side message into the same log queue a script's own
`Debug.log*` uses, so it reaches the console through `withConsoleLogs`,
in order with the script's own output.
-}
logMessage : LogLevel -> String -> PlayingModel -> PlayingModel
logMessage level message model =
    let
        zakState =
            model.zakState
    in
    { model | zakState = { zakState | pendingLogs = zakState.pendingLogs ++ [ { level = level, message = message } ] } }


logError : String -> PlayingModel -> PlayingModel
logError =
    logMessage LogError


{-| Sets `hoverText` -- the "cursor sentence" under the mouse ("Look at hot
dog", "Enter Diner") -- by asking Zak: `Game/SystemHelpers.zak`'s
`_create_hover_name(object)`, a port of real DeloresDev's own function of
that name, for the hovered object's Zak table (a room object's or an
inventory item's alike). A string answer is shown; `nil` (no `name`, or
no such default verb) shows nothing, as does nothing hovered at all.

Read-only by construction: the `State` the call returns is dropped, apart
from its `pendingLogs` (it started out as `model.zakState`, so those are
a superset), so a `Debug.log` inside hover code still reaches the
console. An error is logged on *every* mouse move, deliberately not
deduplicated -- a broken `_create_hover_name` is a bug to fix, not a
state to live with quietly.
-}
createHoverText : Maybe Value -> PlayingModel -> PlayingModel
createHoverText hovered model =
    case hovered of
        Nothing ->
            { model | hoverText = "" }

        Just table ->
            case Actor.queryGlobal "_create_hover_name" [ table ] model.zakState of
                Ok ( value, state ) ->
                    { model
                        | hoverText =
                            case value of
                                VString text ->
                                    text

                                _ ->
                                    ""
                    }
                        |> keepLogs state

                Err message ->
                    logError message { model | hoverText = "" }


{-| Keeps only the `Debug.log*` output of a read-only Zak query (hover
text, the inventory view): `state` began as `model.zakState`, so its
`pendingLogs` are a superset of the model's own.
-}
keepLogs : State -> PlayingModel -> PlayingModel
keepLogs state model =
    let
        zakState =
            model.zakState
    in
    { model | zakState = { zakState | pendingLogs = state.pendingLogs } }


{-| A mouse event's position in screen pixels -- the scene wrapper's own
physical pixels, the space the inventory row (`Engine.Inventory`) lives
in.
-}
screenPoint : Event -> Vec2
screenPoint event =
    let
        ( x, y ) =
            event.offsetPos
    in
    vec2 x y


{-| The Zak table under the mouse: an inventory item first (the row is
drawn on top of the room), else a room object/actor. A JSON-only room
object (no `define_object`, e.g. Diner's counter) has no table -- in
DeloresDev terms it has no `name` -- so it counts as nothing hovered.
-}
hoveredTable : Event -> PlayingModel -> Maybe Value
hoveredTable event model =
    case Inventory.hitTest (screenPoint event) model.inventory of
        Just slot ->
            Just slot.item

        Nothing ->
            let
                room =
                    Zipper.current model.rooms

                roomPoint =
                    toRoomPoint event.offsetPos (sceneScalingFor (loadedSceneAssets room.name model)) model.viewport
            in
            Actor.findAt roomPoint (Engine.actorsInRoom (Just room.id) model.actors)
                |> List.head
                |> Maybe.andThen .zakBehavior


{-| The loaded `"Inventory"` sprite sheet and texture (DeloresDev's own,
`Game/SpriteSheets/Inventory.*`), once both have loaded.
-}
inventoryAssets : PlayingModel -> Maybe ( SpriteSheet, GLTexture.Texture )
inventoryAssets model =
    case ( Dict.get "Inventory" model.spriteSheets, Dict.get "Inventory" model.glTextures ) of
        ( Just (Assets.Loaded sheet), Just (Assets.Loaded texture) ) ->
            Just ( sheet, texture )

        _ ->
            Nothing


{-| The scene wrapper's size in physical (screen) pixels -- the same
`physicalWidth`/`physicalHeight` `sceneView` sizes the canvas with.
-}
screenSize : PlayingModel -> ( Float, Float )
screenSize model =
    let
        maybeSceneAssets =
            loadedSceneAssets (Zipper.current model.rooms).name model

        scaling =
            sceneScalingFor maybeSceneAssets
    in
    ( toFloat (round (canvasWidthFor model.windowWidth scaling * scaling))
    , toFloat (round (canvasHeightFor maybeSceneAssets * scaling))
    )


{-| Re-reads what the current actor carries -- `Game/InventoryHelpers.zak`'s
`_inventory_view()`, asked once per frame (read-only, like hover text)
-- and lays it out on screen (`Engine.Inventory.layout`). Asking every
frame, instead of DeloresDev's own hand-called `refreshInventory()`,
means a pickup, a removal or an item's icon changing can't leave the row
stale. An error is logged every frame, deliberately (see
`createHoverText`).
-}
refreshInventory : PlayingModel -> PlayingModel
refreshInventory model =
    case ( inventoryAssets model, model.currentActorId ) of
        ( Just ( sheet, _ ), Just _ ) ->
            case Actor.queryGlobal "_inventory_view" [] model.zakState of
                Ok ( value, state ) ->
                    let
                        entry itemView =
                            case ( Load.readField state itemView "item", Load.readField state itemView "icon" ) of
                                ( Just item, Just (VString icon) ) ->
                                    Just { item = item, icon = icon }

                                _ ->
                                    Nothing

                        entries =
                            Load.readArray state value
                                |> Maybe.withDefault []
                                |> List.filterMap entry

                        ( width, height ) =
                            screenSize model
                    in
                    { model | inventory = Inventory.layout width height sheet entries }
                        |> keepLogs state

                Err message ->
                    logError message { model | inventory = [] }

        -- Nothing to show yet: the sheet hasn't loaded, or nobody is
        -- selected (`_inventory_view` asks `Actor.current()`, which
        -- raises until `Actor.select` has run).
        _ ->
            { model | inventory = [] }


{-| A thread's own `RuntimeError` (from `Interpreter.tick`). No source line
snippet: a thread error carries no file identity to look one up with.
-}
threadErrorMessage : RuntimeError -> String
threadErrorMessage error =
    "Zak thread error: " ++ Zak.Helpers.describeRuntimeErrorAt error


loadingUpdate : Msg -> LoadingModel -> ( Model, Cmd Msg )
loadingUpdate msg loading =
    case msg of
        SourceReceived key (Ok text) ->
            tryStartPlaying { loading | loaded = loading.loaded + 1, sources = Dict.insert key (Assets.Loaded text) loading.sources }

        SourceReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading " ++ key), Cmd.none )

        SceneReceived key (Ok scene) ->
            tryStartPlaying { loading | loaded = loading.loaded + 1, scenes = Dict.insert key (Assets.Loaded scene) loading.scenes }

        SceneReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading scene " ++ key), Cmd.none )

        SpriteSheetDataReceived key (Ok spriteSheet) ->
            tryStartPlaying { loading | loaded = loading.loaded + 1, spriteSheetData = Dict.insert key (Assets.Loaded spriteSheet) loading.spriteSheetData }

        SpriteSheetDataReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading sprite sheet " ++ key), Cmd.none )

        TextureReceived key (Ok texture) ->
            tryStartPlaying { loading | loaded = loading.loaded + 1, textures = Dict.insert key (Assets.Loaded texture) loading.textures }

        TextureReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading atlas texture for " ++ key), Cmd.none )

        CostumeReceived key (Ok animations) ->
            tryStartPlaying { loading | loaded = loading.loaded + 1, costumes = Dict.insert key (Assets.Loaded animations) loading.costumes }

        CostumeReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading costume " ++ key), Cmd.none )

        GotWindowWidth width ->
            ( Loading { loading | windowWidth = width }, Cmd.none )

        GotRandomSeed time ->
            ( Loading { loading | randomSeedMillis = Time.posixToMillis time }, Cmd.none )

        WindowResized width _ ->
            ( Loading { loading | windowWidth = toFloat width }, Cmd.none )

        _ ->
            ( Loading loading, Cmd.none )


{-| The first `Failed` message across every one of `loading`'s five
dicts, if any -- checked before the "is everything `Loaded` yet" gate
below, since a real failure should stop the game, not hang it waiting
for a fetch that already failed.
-}
firstFailure : LoadingModel -> Maybe String
firstFailure loading =
    let
        failureIn dict =
            Dict.values dict
                |> List.filterMap
                    (\status ->
                        case status of
                            Assets.Failed message ->
                                Just message

                            _ ->
                                Nothing
                    )
                |> List.head
    in
    [ failureIn loading.sources
    , failureIn loading.scenes
    , failureIn loading.spriteSheetData
    , failureIn loading.textures
    , failureIn loading.costumes
    ]
        |> List.filterMap identity
        |> List.head


{-| Checked after every `*Received` message -- only actually starts the
game once every one of `Manifest`'s files has landed `Loaded` in all
five `loading` dicts; otherwise just keeps waiting, whichever ones
arrived first. Unlike the old staged `Loading -> Booting -> Playing`
flow, there's no second wait once this succeeds: every costume/texture
`ActorPlaceAt` could ever need is already real by the time boot's Zak
`main()` runs, so `startPlaying` applies its `changes` immediately.
-}
tryStartPlaying : LoadingModel -> ( Model, Cmd Msg )
tryStartPlaying loading =
    case firstFailure loading of
        Just message ->
            ( BootFailed message, Cmd.none )

        Nothing ->
            case ( Assets.allLoadedDict loading.sources, Assets.allLoadedDict loading.scenes, Assets.allLoadedDict loading.spriteSheetData ) of
                ( Just sourceTexts, Just scenes, Just spriteSheetData ) ->
                    case ( Assets.allLoadedDict loading.textures, Assets.allLoadedDict loading.costumes ) of
                        ( Just textures, Just costumes ) ->
                            startPlaying loading sourceTexts scenes spriteSheetData textures costumes

                        _ ->
                            ( Loading loading, Cmd.none )

                _ ->
                    ( Loading loading, Cmd.none )


{-| Runs Zak's boot chain and applies its resulting `changes` -- the
whole reason this can happen in one step, unlike the old
`tryStartPlaying`/`finishBooting` split, is that every costume/texture
`ActorPlaceAt`'s anchor math could need is already `Loaded` in `scenes`/
`spriteSheetData`/`textures`/`costumes` by the time this runs: nothing
is ever placed against a costume size of `vec2 0 0` and corrected later.
-}
startPlaying : LoadingModel -> Dict String String -> Dict String Scene -> Dict String SpriteSheet -> Dict String GLTexture.Texture -> Dict String (List Animation) -> ( Model, Cmd Msg )
startPlaying loading sourceTexts loadedScenes spriteSheetData textures costumes =
    let
        -- Rooms get their engine ids here: 1, 2, ... in name order (their
        -- own namespace, apart from actors).
        scenes =
            loadedScenes
                |> Dict.toList
                |> List.indexedMap (\index ( name, scene ) -> ( name, { scene | id = index + 1 } ))
                |> Dict.fromList
    in
    case Dict.get startingSceneName scenes of
        Nothing ->
            ( BootFailed ("Oops! Starting scene " ++ startingSceneName ++ " not found in Manifest.scenes"), Cmd.none )

        Just startingScene ->
            let
                -- Every loaded scene's own geometry becomes real,
                -- clickable object-actors, not just the starting room's --
                -- "there's nothing special about the starting room," the
                -- same principle `buildScenes` already applies to the room
                -- `Zipper` itself, above. `ChangeRoom`'s own handler only
                -- ever updates the *arriving* actor's record, it never
                -- creates a destination room's object-actors, so this is
                -- the one place that has to happen for any of them. Each
                -- object gets its own id, from `Engine.firstObjectId` on,
                -- so names repeated across rooms (`star1`, `streetLight1`)
                -- stay distinct actors.
                allObjectActors =
                    scenes
                        |> Dict.values
                        |> List.foldl
                            (\scene ( acc, nextId ) ->
                                let
                                    ( objects, next ) =
                                        Actor.objectActors nextId scene
                                in
                                ( Dict.union acc objects, next )
                            )
                            ( Dict.empty, Engine.firstObjectId )
                        |> Tuple.first

                modelWithActors =
                    initPlaying loading.windowWidth startingScene scenes spriteSheetData textures costumes sourceTexts
                        |> (\model ->
                                { model
                                    | actors = allObjectActors
                                    , zakState =
                                        reseedZakState loading.randomSeedMillis model.zakState
                                            |> Boot.seedRooms model.rooms allObjectActors
                                }
                           )

                ( bootedModel, changes ) =
                    case Boot.attachBehaviors sourceTexts modelWithActors.zakEnv modelWithActors.zakState modelWithActors.actors modelWithActors.rooms of
                        Ok result ->
                            ( { modelWithActors | actors = result.actors, rooms = result.rooms, zakState = result.state }, result.changes )

                        Err error ->
                            -- As if Engine.Boot's sources had defined nothing -- every
                            -- actor/room just keeps using `Actor.elmDispatch`'s generic
                            -- fallback replies, same as before this module existed.
                            -- Logged, not silent: a broken .zak file used to fail with
                            -- zero diagnostic signal anywhere. `Zak.Helpers.formatError`
                            -- needs the failing source's own text for its line snippet --
                            -- `Boot.bootFile` is the one file `attachBehaviors` actually
                            -- runs directly, so that's the text looked up here. A
                            -- `RuntimeError` that actually originated inside a file
                            -- `Boot.zak` merely `import`ed still renders against
                            -- `Boot.zak`'s own text, so the row/col and message are
                            -- always right but the printed source line may not be --
                            -- `RuntimeError`/`AtPosition` carries no file identity to
                            -- fix that with.
                            let
                                message =
                                    case error of
                                        Boot.ScriptError scriptError ->
                                            Zak.Helpers.formatError
                                                (Dict.get Boot.bootFile sourceTexts |> Maybe.withDefault "")
                                                scriptError

                                        Boot.BootFileNotFound ->
                                            "Boot error: " ++ Boot.bootFile ++ " was not found among the loaded Zak sources"
                            in
                            ( logError ("Zak boot error (a .zak source failed to parse/run; continuing as if it defined nothing): " ++ message) modelWithActors
                            , []
                            )

                -- `dt = 0` is fine here -- nothing boot-time produces depends on
                -- elapsed time (no `Wait`, no animation timing).
                afterBoot =
                    applyChangesHelp 0 changes bootedModel

                -- Placing the starting actor into the starting room is now
                -- real content too -- `Boot.zak`'s own `main()` ends with a
                -- real `Scene.enter_from(Diner.MainStreetDoor)` call, which
                -- queues its own `ChangeRoom` effect exactly like any other
                -- door transition, already applied above as part of
                -- `changes`/`afterBoot`. Nothing left to synthesize here --
                -- `afterBoot` already reflects it. Only the "did boot even
                -- select someone" warning survives, unrelated to placement
                -- itself: a broken boot script can still skip `Actor.select`
                -- (in which case `Scene.enter_from`'s own effect would have
                -- failed loudly too, via `UndefinedName "_current_actor"" --
                -- this is a defence-in-depth check, not the only signal).
                newModel =
                    case afterBoot.currentActorId of
                        Just _ ->
                            afterBoot

                        Nothing ->
                            logMessage LogWarning "Zak boot warning: main() never called Actor.select -- no actor is placed in the starting room" afterBoot
            in
            ( Playing newModel, Cmd.none )


{-| `Zak.Interpreter.initialWorld` (called once, inside `initPlaying`) is
pure, so `zakState.randomSeed` always starts from the same fixed default
(`Zak.Interpreter.seedState`'s own `Random.initialSeed 0`) -- harmless
for loading itself (nothing in this game's boot-time `enter`/`exit`
hooks calls a `Random.*` native), but real entropy for actual gameplay
has to come from somewhere the interpreter itself can't reach. `millis`
is `loading.randomSeedMillis`, populated by `GotRandomSeed`/`Time.now`
(fired alongside every other `init` `Cmd`) well before either real
`.zak` source or scene asset finishes its own HTTP round trip, so this
almost always overwrites the fixed default with real entropy before the
player can do anything that would call a `Random.*` native itself.
-}
reseedZakState : Int -> State -> State
reseedZakState millis zakState =
    { zakState | randomSeed = Random.initialSeed millis }


playingUpdate : Msg -> PlayingModel -> ( PlayingModel, Cmd Msg )
playingUpdate msg model =
    case msg of
        AnimationFrame time ->
            let
                -- Turn into seconds, clamped to a sane maximum -- guards
                -- against two real cases, not just a defensive nicety:
                -- `initPlaying.lastFrameTime` starts at the Unix epoch, so
                -- the very first tick would otherwise compute a dt of
                -- literally billions of seconds (discovered live: it
                -- froze SceneFx.blindsUp fully "closed" forever, since its own
                -- 0.4s duration is instantly blown through in one huge
                -- step -- see SceneFx.update -- and sent every dt-driven actor
                -- update just as far out); a backgrounded tab resuming
                -- later would hit the same problem for the same reason.
                dt =
                    min (1 / 15) (toFloat (Time.posixToMillis time - Time.posixToMillis model.lastFrameTime) / 1000)

                room =
                    Zipper.current model.rooms

                actors =
                    Engine.actorsInRoom (Just room.id) model.actors

                newModel =
                    List.foldl
                        (\a accum ->
                            let
                                ( arrived, updatedActor ) =
                                    Actor.update dt a

                                -- Keeps `actor.zOrder` genuinely
                                -- position-driven for a real costumed
                                -- actor (Delores/Dave/...), refreshed
                                -- every frame right alongside its own
                                -- position -- an object-actor's is
                                -- static, set once at promotion, and
                                -- never touched here (`Actor.costumeName`
                                -- only resolves for a real, separately
                                -- fetched costume, never a promoted scene
                                -- object). See `Engine.Actor.actorZOrder`'s
                                -- own doc for the numeric scheme.
                                newActor =
                                    case Actor.costumeName accum.zakState updatedActor of
                                        Just _ ->
                                            let
                                                size =
                                                    actorSize model updatedActor

                                                y =
                                                    (Actor.absAnchor size updatedActor).y
                                            in
                                            { updatedActor | zOrder = Actor.actorZOrder room.size.y y, costumeSize = Just size }

                                        Nothing ->
                                            updatedActor

                                accumWithActor =
                                    { accum | actors = Dict.insert a.id newActor accum.actors }
                            in
                            case ( arrived, newActor.zakBehavior ) of
                                ( True, Just targetValue ) ->
                                    -- A `Walking` motor just completed --
                                    -- call the Zak-side `_on_actor_arrived`
                                    -- (`Game/SystemHelpers.zak`) unconditionally,
                                    -- same as real `_actorArrived` firing on
                                    -- every arrival; it decides for itself
                                    -- whether `self._exec` (a verb deferred
                                    -- by `exec_sentence`) is actually waiting.
                                    let
                                        ( changes, newZakState ) =
                                            Actor.callGlobal "_on_actor_arrived" [ targetValue ] accumWithActor
                                    in
                                    { accumWithActor | zakState = newZakState, pendingChanges = accumWithActor.pendingChanges ++ changes }

                                _ ->
                                    accumWithActor
                        )
                        model
                        actors
                        |> SceneFx.update dt
                        |> applyChanges dt
                        |> Viewport.update dt (actorSize model)
                        |> tickZak dt
                        |> refreshInventory
            in
            ( { newModel | lastFrameTime = time }, Cmd.none )

        MouseMoved event ->
            -- The hover text previews what a left-click would do -- built
            -- in Zak (`createHoverText`), for an inventory item (checked
            -- first: the row is drawn on top) or a room object alike.
            ( createHoverText (hoveredTable event model) model
            , Cmd.none
            )

        MouseClicked event ->
            let
                room =
                    Zipper.current model.rooms

                roomPoint =
                    toRoomPoint event.offsetPos (sceneScalingFor (loadedSceneAssets room.name model)) model.viewport
            in
            -- Don't start another script if we still consuming
            --    changes from previous run
            if List.isEmpty model.pendingChanges then
                case Inventory.hitTest (screenPoint event) model.inventory of
                    Just slot ->
                        -- An inventory item: its default verb on a left
                        -- click, look_at on a right one (the verb pop-up
                        -- the real engine opens there doesn't exist yet).
                        -- `exec_sentence` runs it right away, no walking
                        -- (real `execSentence`'s inventory branch).
                        let
                            verb =
                                if event.button == SecondButton then
                                    Verb.look_at

                                else
                                    Actor.defaultVerbOf model.zakState slot.item

                            ( changes, newZakState ) =
                                Actor.callGlobal "_on_object_clicked" [ VString verb, slot.item, VNil ] model
                        in
                        ( { model | pendingChanges = changes, zakState = newZakState }
                        , Cmd.none
                        )

                    Nothing ->
                        case Actor.findAt roomPoint (Engine.actorsInRoom (Just room.id) model.actors) of
                            target :: _ ->
                                -- Found a clicked actor: right-click always
                                -- resolves to a look -- the popup verb list
                                -- this would normally open (the real
                                -- engine's `openVerbsFor`) is deferred.
                                let
                                    verb =
                                        if event.button == SecondButton then
                                            Verb.look_at

                                        else
                                            Actor.defaultVerb target model.zakState

                                    ( changes, newZakState ) =
                                        execSentence verb target model
                                in
                                ( { model | pendingChanges = changes, zakState = newZakState }
                                , Cmd.none
                                )

                            [] ->
                                -- Clicked on room instead
                                let
                                    changes =
                                        case model.currentActorId |> Maybe.andThen (\id -> Actor.get id model.actors) of
                                            Just hero ->
                                                if Actor.isCloseTo (actorSize model hero) roomPoint hero then
                                                    []

                                                else
                                                    [ ActorWalkTo hero.id roomPoint
                                                    ]

                                            Nothing ->
                                                -- Nobody's selected yet -- no one to walk.
                                                []
                                in
                                --
                                ( { model
                                    | pendingChanges = changes
                                  }
                                , Cmd.none
                                )

            else
                ( model, Cmd.none )

        WindowResized width _ ->
            ( resizeViewportAndHud (toFloat width) model, Cmd.none )

        GotWindowWidth width ->
            ( resizeViewportAndHud width model, Cmd.none )

        _ ->
            ( model, Cmd.none )


{-| The one entry point every `MouseClicked` verb-dispatch call site now
goes through -- calls the Zak-side `_on_object_clicked` (`Game/
SystemHelpers.zak`, via `Actor.callGlobal`), which owns the whole "walk
there first, then react" orchestration this used to be `Actor.runScript`/
`Engine.Actor`'s own pending-verb machinery (see the plan for the full
before/after).

`target.zakBehavior == Nothing` (a pure JSON-geometry object with no
matching `define_object` call at all, e.g. Diner's own `counter`/
`kitchen`) is a narrow, deliberate exception, handled directly in Elm
rather than passed into `_on_object_clicked` as `nil` -- the Zak side
assumes a real table (`target._room`, `Actor.use_position(target)`, ...),
and there's nothing Zak-meaningful to walk-then-react about for an object
that was never `define_object`d at all. Matches the old `elmDispatch`'s
own exact reply for this case, just without a walk first (the old
`runScript` never walked for one either, since dispatch was always
immediate whenever `zakDispatch` had nothing to find).
-}
execSentence : VerbId -> Actor -> PlayingModel -> ( List WorldChange, State )
execSentence verb target model =
    case target.zakBehavior of
        Just targetValue ->
            Actor.callGlobal "_on_object_clicked" [ VString verb, targetValue, VNil ] model

        Nothing ->
            case model.currentActorId of
                Just actorId ->
                    ( [ ActorSay actorId "Nothing happens." ], model.zakState )

                Nothing ->
                    ( [], model.zakState )


applyChanges : Float -> PlayingModel -> PlayingModel
applyChanges dt model =
    applyChangesHelp dt model.pendingChanges model


{-| Refreshes every actor's live-state snapshot, advances every
currently-suspended Zak thread by one scheduler step, then drains and applies
whatever `Engine.Actor`'s natives (`say_line`/`shut_up`/`walk_to`) queued
this tick — the "point 3" effect bridge: `Interpreter.drainEffects` hands
back plain `Effect`s, `Engine.Load.toWorldChange` decodes each into a real
`WorldChange` (silently dropping anything unrecognized — there's no
script left running by this point to raise an error against), and the
result joins `pendingChanges` the same way a click-driven verb script's
own changes already do.

Real dispatch exists now (`Actor.callGlobal`, this module's own
`_on_object_clicked`/`_on_actor_arrived` call sites), so `model.zakState`
is no longer threadless from the start the way an earlier version of this
doc claimed — a script can genuinely have a thread suspended
(`Thread.wait_for`/`Thread.join`) by the time this runs on any given
frame.

**`Actor.refreshLiveState model.actors` runs first, every frame** — not
just from `callGlobal` at click/arrival time the way it used to be the
only call site for. A thread suspended on something like
`while Actor.walking?(actor): Thread.wait_for(0) end` (the mechanism
`breakwhilewalking`/`breakwhiletalking`-equivalent Zak sugar would have to
be built from — no such sugar exists yet) resumes here, every tick, and
needs `_walking?`/`_talking?` to actually be fresh *this* frame, not
whatever they were at the last click. `model.actors` is already this
frame's own updated state by the time `tickZak` runs (last in the
per-frame pipe, after `Actor.update`/arrival-dispatch/`applyChanges`), so
no reordering elsewhere was needed for this to be correct. Safe to call
unconditionally every frame specifically because `Engine.Actor.stampActor`
(what this ultimately calls) reuses each actor's own `_position`/
`_use_position` heap cell in place rather than allocating a fresh one
every call — see `stampActor`'s/`buildPointTable`'s own doc for why that
mattered here (a real, otherwise-unbounded heap-growth bug, not a
hypothetical one).

Per-thread runtime errors from a bad resume (the thread itself is
dropped by `Interpreter.tick`) go to the browser console, via
`logError`/`withConsoleLogs`.

-}
tickZak : Float -> PlayingModel -> PlayingModel
tickZak dt model =
    let
        freshState =
            Actor.refreshLiveState model.actors model.zakState

        ( state1, threadErrors ) =
            Interpreter.tick dt freshState

        ( effects, state2 ) =
            Interpreter.drainEffects state1

        changes =
            List.filterMap Load.toWorldChange effects
    in
    -- `tick` accumulates errors newest-first; reversed to log them in the
    -- order the threads actually failed.
    List.foldl (threadErrorMessage >> logError)
        { model | zakState = state2, pendingChanges = model.pendingChanges ++ changes }
        (List.reverse threadErrors)


applyChangesHelp : Float -> List WorldChange -> PlayingModel -> PlayingModel
applyChangesHelp dt changes model =
    case changes of
        change :: rest ->
            case change of
                ActorSay actorId text ->
                    let
                        newActors =
                            Engine.updateActor actorId (Actor.setBalloon text) model.actors
                    in
                    applyChangesHelp dt rest { model | actors = newActors }

                ActorWalkTo actorId target ->
                    let
                        size =
                            Actor.get actorId model.actors
                                |> Maybe.map (actorSize model)
                                |> Maybe.withDefault (Vector2.vec2 0 0)

                        walkboxes =
                            (Zipper.current model.rooms).walkboxes

                        newActors =
                            Engine.updateActor actorId
                                (Actor.walkTo size walkboxes target)
                                model.actors

                        newModel =
                            { model | actors = newActors }
                    in
                    -- If `walkTo` didn't actually start a `Walking`
                    -- motor (already close enough), there's no future
                    -- motor-completion tick to call the Zak-side
                    -- `_on_actor_arrived` with -- call it right here
                    -- instead, same as the other trigger site (`Main.
                    -- elm`'s per-tick loop), unconditionally.
                    case Actor.get actorId newActors of
                        Just actor ->
                            if Actor.getWalking actor == Nothing then
                                case actor.zakBehavior of
                                    Just targetValue ->
                                        let
                                            ( resolvedChanges, newZakState ) =
                                                Actor.callGlobal "_on_actor_arrived" [ targetValue ] newModel
                                        in
                                        applyChangesHelp dt (resolvedChanges ++ rest) { newModel | zakState = newZakState }

                                    Nothing ->
                                        applyChangesHelp dt rest newModel

                            else
                                applyChangesHelp dt rest newModel

                        Nothing ->
                            applyChangesHelp dt rest newModel

                ActorStopWalking actorId ->
                    applyChangesHelp dt rest { model | actors = Engine.updateActor actorId Actor.stopWalking model.actors }

                ActorWalkForward actorId distance ->
                    case Actor.get actorId model.actors of
                        Just actor ->
                            let
                                size =
                                    actorSize model actor

                                target =
                                    Vector2.add (Actor.absAnchor size actor)
                                        (Vector2.scale distance (Vector2.fromDirection actor.direction))
                            in
                            applyChangesHelp dt (ActorWalkTo actorId target :: rest) model

                        Nothing ->
                            applyChangesHelp dt rest model

                ActorSetHotspot actorId rect ->
                    applyChangesHelp dt rest { model | actors = Engine.updateActor actorId (Actor.setHotspot rect) model.actors }

                ActorSetLayerVisible actorId layer visible ->
                    applyChangesHelp dt rest { model | actors = Engine.updateActor actorId (Actor.setLayerVisible layer visible) model.actors }

                ActorSetIgnoresWalkboxes actorId ignoresWalkboxes ->
                    applyChangesHelp dt rest { model | actors = Engine.updateActor actorId (Actor.setIgnoresWalkboxes ignoresWalkboxes) model.actors }

                ActorSetInteractive actorId interactive ->
                    applyChangesHelp dt rest { model | actors = Engine.updateActor actorId (Actor.setInteractive interactive) model.actors }

                ChangeRoom actorId doorId threadMark ->
                    let
                        -- Captured before `room` below is reassigned to
                        -- the destination scene -- `runExit` needs to
                        -- fire on the scene actually being left, not on
                        -- wherever we're headed.
                        oldRoom =
                            Zipper.current model.rooms
                    in
                    case Actor.get doorId model.actors of
                        Nothing ->
                            -- Stop consuming changes and just show an error
                            { model | pendingChanges = [ ScriptError ("No door with id " ++ String.fromInt doorId) ] }

                        Just door ->
                            case door.roomId of
                                Just roomId ->
                                    case Scene.find roomId model.rooms of
                                        Just newRooms ->
                                            let
                                                room =
                                                    Zipper.current newRooms

                                                scaling =
                                                    sceneScalingFor (loadedSceneAssets room.name model)

                                                height =
                                                    canvasHeightFor (loadedSceneAssets room.name model)

                                                width =
                                                    canvasWidthFor model.windowWidth scaling

                                                newViewport =
                                                    Viewport.init width height room.size.x room.size.y
                                                        |> Viewport.setFollowMode actorId

                                                size =
                                                    Actor.get actorId model.actors
                                                        |> Maybe.map (actorSize model)
                                                        |> Maybe.withDefault (Vector2.vec2 0 0)

                                                newActors =
                                                    Engine.updateActor actorId (Actor.placeIntoRoom size (Actor.absUsePosition door) (Direction.opposite door.useDirection) roomId) model.actors

                                                -- Queue changes found in room "exit" and "enter" scripts
                                                -- (Zak-first, same fallback shape Actor.runScript uses).
                                                -- TWP's order: the old room's exit hook, then its local
                                                -- threads stop, then the new room's enter hook.
                                                ( exitChanges, zakState1 ) =
                                                    Scene.runExit oldRoom actorId model.zakState

                                                ( enterChanges, zakState2 ) =
                                                    Scene.runEnter room actorId (Actor.stampCurrentScene room (Scene.stopLocalThreads threadMark zakState1))

                                                nextChanges =
                                                    List.concat [ rest, exitChanges, enterChanges ]
                                            in
                                            applyChangesHelp dt
                                                nextChanges
                                                { model
                                                    | viewport = newViewport
                                                    , rooms = newRooms
                                                    , actors = newActors
                                                    , zakState = zakState2
                                                }

                                        Nothing ->
                                            -- Stop consuming changes and just show an error
                                            { model | pendingChanges = [ ScriptError ("Cannot find room " ++ String.fromInt roomId ++ " to change to") ] }

                                Nothing ->
                                    -- Stop consuming changes and just show an error
                                    { model | pendingChanges = [ ScriptError ("Door " ++ door.name ++ " is not in room") ] }

                ActorPlayAnimation actorId animationName loop ->
                    let
                        newActors =
                            Engine.updateActor actorId (Actor.setAnimation animationName (Engine.Playing { startTime = model.lastFrameTime, loop = loop })) model.actors
                    in
                    -- Fire-and-continue, same as ActorSay/ActorWalkTo --
                    -- Actor.play_animation/loop_animation have no
                    -- blocking argument at the Zak level at all.
                    applyChangesHelp dt rest { model | actors = newActors }

                ActorSetState actorId state instant ->
                    let
                        playback =
                            if instant then
                                Engine.Settled

                            else
                                Engine.Playing { startTime = model.lastFrameTime, loop = False }
                    in
                    -- Fire-and-continue, like ActorPlayAnimation. Applies
                    -- to an object in any room (all of them are actors from
                    -- load time), so a door's pair can change while unseen.
                    applyChangesHelp dt rest { model | actors = Engine.updateActor actorId (Actor.setState state playback) model.actors }

                CreateActor id name value ->
                    -- Boot's own `main()` is the one real caller today
                    -- (via Engine.Boot.attachBehaviors, which now routes
                    -- every WorldChange it drains through this same
                    -- function instead of its own separate copy -- see
                    -- that module's own doc), but nothing here is
                    -- boot-specific: a live script calling
                    -- Actor.define_actor(...) mid-game gets a genuine new
                    -- actor too.
                    let
                        newActors =
                            Dict.insert id (Actor.make id name |> Actor.setZakBehavior value) model.actors
                    in
                    applyChangesHelp dt rest { model | actors = newActors }

                SelectActor actorId ->
                    -- `Actor.select`'s own Elm-side half -- the
                    -- Zak-side half (`_current_actor`, readable via
                    -- `Actor.current()`) is already live by the time
                    -- this drains, via `Zak.Runtime.bindGlobal` inside
                    -- the native itself. This is what replaces the old,
                    -- hardcoded `Engine.Actor.heroId` constant.
                    applyChangesHelp dt rest { model | currentActorId = Just actorId }

                ActorPlaceAt actorId roomId pos ->
                    let
                        newActors =
                            Engine.updateActor actorId (\a -> Actor.placeIntoRoom (actorSize model a) pos a.direction roomId a) model.actors
                    in
                    applyChangesHelp dt rest { model | actors = newActors }

                ActorSetCostume actorId name ->
                    let
                        newActors =
                            Engine.updateActor actorId (Actor.setCostume name) model.actors
                    in
                    -- Fire-and-continue, same as ActorPlayAnimation --
                    -- Actor.set_costume has no blocking argument at the
                    -- Zak level either. No fetch to trigger here any
                    -- more, either -- every costume `name` could ever
                    -- name is already `Loaded` in `model.costumeAnimations`
                    -- (see `LoadingModel`), so this is a pure state change.
                    applyChangesHelp dt rest { model | actors = newActors }

                ActorSetUsePosition actorId pos dir ->
                    let
                        newActors =
                            Engine.updateActor actorId (Actor.setUsePosition pos >> Actor.setUseDirection dir) model.actors
                    in
                    applyChangesHelp dt rest { model | actors = newActors }

                ActorUpdate actorId fn ->
                    let
                        newActors =
                            Engine.updateActor actorId fn model.actors
                    in
                    applyChangesHelp dt rest { model | actors = newActors }

                Wait timeout ->
                    -- Timeout expired?
                    if timeout > 0 then
                        let
                            newChanges =
                                Wait (timeout - dt) :: rest
                        in
                        { model | pendingChanges = newChanges }

                    else
                        applyChangesHelp dt rest model

                -- WaitFor signalId ->
                --     -- Signal broadcasted?
                --     if Set.member signalId model.signals then
                --         let
                --             newSignals =
                --                 Set.remove signalId model.signals
                --         in
                --         -- Consume mext change
                --         applyChangesHelp dt rest { model | signals = newSignals }
                --     else
                --         model
                ActorSetDirection actorId direction ->
                    let
                        newActors =
                            Engine.updateActor actorId (Actor.setDirection direction) model.actors
                    in
                    applyChangesHelp dt rest { model | actors = newActors }

                ScriptError message ->
                    applyChangesHelp dt rest (logError message model)

                SilenceAllActors ->
                    applyChangesHelp dt
                        rest
                        { model | actors = Dict.map (\_ -> Actor.silence) model.actors }

                StartFx fx ->
                    applyChangesHelp dt rest (setFx fx model)

        [] ->
            -- No more changes to apply
            { model | pendingChanges = [] }


toRoomPoint point scaling viewport =
    point
        |> Geometry.toVec2
        |> Vector2.scale (1 / scaling)
        |> Vector2.add (Viewport.translation viewport)


view model =
    case model of
        Playing model_ ->
            playingView model_

        Loading loading ->
            H.main_ []
                [ H.div [ A.class "loading" ]
                    [ H.text ("Loading " ++ String.fromInt loading.loaded ++ " / " ++ String.fromInt Manifest.totalFiles) ]
                ]

        BootFailed message ->
            H.main_ []
                [ H.div [ A.class "loading" ] [ H.text message ]
                ]


playingView : PlayingModel -> Html Msg
playingView model =
    H.main_ []
        [ H.div [ A.class "scene" ]
            [ sceneView model
            ]
        ]


mouseOptions : EventOptions
mouseOptions =
    { stopPropagation = True
    , preventDefault = True
    }


{-| Resolves an actor's own costume assets for this frame, from whichever
source its kind uses (`Engine.isObject`, the id range):

  - a room object's animations come from its room's JSON
    (`ObjectEntry.animations`, found by name in the current room's
    `sceneAssets.scene.objects`), drawn with that room's already-loaded
    sprite sheet and texture;
  - a character wears a separately loaded, Zak-named costume
    (`Actor.costumeName`: `default_costume`, or `Actor.set_costume`'s
    runtime override).

`Nothing` for an object with no animations (a hotspot or spot marker) or a
character whose costume isn't loaded. See `design/Engine
Implementation.md`'s "Costume" section.
-}
resolveCostumeAssets : PlayingModel -> SceneAssets -> Actor -> Maybe Actor.CostumeAssets
resolveCostumeAssets model sceneAssets actor =
    if Engine.isObject actor.id then
        sceneAssets.scene.objects
            |> List.filter (\object -> object.name == actor.name)
            |> List.head
            |> Maybe.andThen
                (\object ->
                    case object.animations of
                        [] ->
                            Nothing

                        animations ->
                            Just
                                { animations = animations
                                , spriteSheet = sceneAssets.spriteSheet
                                , texture = sceneAssets.texture
                                }
                )

    else
        Actor.costumeName model.zakState actor |> Maybe.andThen (\name -> loadedCostumeAssets name model)


{-| An actor's own entities for this frame -- resolves its `CostumeAssets`
(`resolveCostumeAssets`, covering both a fetched costume and a room's own
object animations) then delegates the actual entity-building to
`Engine.Actor.toEntity`, the same "resolve which assets apply here,
build entities in `Engine.*`" split `Engine.Scene`'s own old `frameEntity`/
`objectEntity` already established. `[]` whenever nothing resolves at
all -- no costume field on this actor's `zakBehavior`, no matching room
object with animations either, or the resolved costume's assets haven't
finished loading yet. Called once per actor in the current room
(`sceneView`), so any actor with a real costume -- fetched or
room-embedded -- gets full rendering "for free," costumed actor and
object alike.

Also resolves the real, room-driven render scale here -- `Engine.Scene.
scaleAt`, fed `sceneAssets.scene.scaling` (parsed via `Scene.parseScaling`
-- already normalized into this codebase's own top-down convention at
conversion time, `scripts/convert_wimpy.py`, so no `roomHeight` needed
here anymore) and this actor's own anchor Y (`pivot.y`, below) -- not raw
`actor.position`, which differs from the anchor by a real, non-trivial
amount for the default bottom-center anchor ratio.

`pivot` (`Actor.absAnchor size actor`, the "where this actor is actually
standing" point `walkTo`/`isCloseTo`/`ChangeRoom` already use) is passed
through to `Engine.Actor.toEntity` alongside `scale` itself, not just
used for the scale-curve lookup above -- `scale` needs to pivot around
this exact same point when it's actually applied to the sprite
(`Engine.Actor.rigEntities`/`spriteEntity`), or a scaled actor's
feet visibly detach from wherever she's standing (confirmed live this
session: shrinking Delores around her sprite's own geometric center,
`actor.position`, instead of this anchor point, pulls her feet up off a
doorway she's standing in as she scales down approaching it).

Computed uniformly for every actor, objects included -- cheap, pure
arithmetic over 1-2 short strings, consistent with this codebase's
existing "recompute per frame, don't cache" convention -- `Engine.Actor.
toEntity`'s own internal branch is what actually decides whether either
value is used (only a real costumed actor's rig, never a static object).

-}
actorEntities : Mat4 -> Vec2 -> PlayingModel -> SceneAssets -> Actor -> List ( Int, WebGL.Entity )
actorEntities projectionMatrix camera model sceneAssets actor =
    case resolveCostumeAssets model sceneAssets actor of
        Just costumeAssets ->
            let
                size =
                    actorSize model actor

                pivot =
                    Actor.absAnchor size actor

                scale =
                    Scene.scaleAt (Scene.parseScaling sceneAssets.scene.scaling) pivot.y
            in
            Actor.toEntity projectionMatrix camera ambientLight model.lastFrameTime costumeAssets scale pivot actor

        Nothing ->
            []


{-| The ambient tint sprites and background tiles are drawn with: pure
white, which leaves them unchanged. The room's own value
(`Scene.ambientLight`, from its JSON) isn't used for now: in TWP ambient
never touches the background art, only lit objects, and nothing here is
lit yet (see `design/Lighting.md`).
-}
ambientLight : Color
ambientLight =
    -- sceneAssets.scene.ambientLight
    Color.white


sceneView : PlayingModel -> Html Msg
sceneView model =
    let
        room =
            Zipper.current model.rooms

        -- A room whose real `Scene`/`SpriteSheet`/`Texture` have all
        -- loaded renders via one fully z-sorted WebGL canvas (`Engine
        -- .Scene.entitiesWithZOrder`, combined with Delores's own entity
        -- and `Fx`'s own entities). Every other room (no matching
        -- `Scene` at all) draws nothing here -- can't happen once
        -- `Playing` (every room in `Manifest.scenes` is `Loaded` before
        -- boot even runs), kept as a total case only because `LoadStatus`
        -- itself still has to be pattern-matched.
        maybeSceneAssets =
            loadedSceneAssets room.name model

        -- The camera window itself: `scaling` is the current room's own
        -- authored pixels-per-unit (`sceneScalingFor`), `height` its own
        -- authored room height (`canvasHeightFor` -- always shown in
        -- full, no vertical letterboxing/panning), and `width` however
        -- much of the room's own horizontal extent fits the page's
        -- actual width at that scaling (`canvasWidthFor`) -- spanning
        -- the full page width is the point (`model.windowWidth`), not a
        -- fixed size. `physicalWidth`/`physicalHeight` are that same
        -- window in real screen pixels -- the WebGL canvas' own backing
        -- buffer, and (see below) this wrapper's own CSS box.
        scaling =
            sceneScalingFor maybeSceneAssets

        height =
            canvasHeightFor maybeSceneAssets

        width =
            canvasWidthFor model.windowWidth scaling

        physicalWidth =
            round (width * scaling)

        physicalHeight =
            round (height * scaling)
    in
    H.div
        [ A.class "scene__canvas"
        , A.style "position" "relative"

        -- Establishes a real stacking context (position:relative alone
        -- doesn't) so the WebGL canvas' own `position: absolute` stays
        -- scoped to *this* wrapper rather than escaping to the page's
        -- own root stacking context.
        , A.style "z-index" "0"

        -- With the old `Canvas.toHtmlWith` element gone, nothing else
        -- here sits in normal document flow (the WebGL canvas below is
        -- `position: absolute`, contributing no size of its own to a
        -- parent) -- so this wrapper needs its own explicit size,
        -- otherwise it collapses to zero and every mouse-offset/overlay
        -- calculation below breaks.
        , A.style "width" (String.fromInt physicalWidth ++ "px")
        , A.style "height" (String.fromInt physicalHeight ++ "px")
        , A.tabindex 0
        , Mouse.onClick MouseClicked
        , Mouse.onWithOptions "contextmenu" mouseOptions MouseClicked
        , Mouse.onMove MouseMoved
        ]
        (List.concat
            [ case maybeSceneAssets of
                Just assets ->
                    let
                        cameraOffset =
                            Viewport.translation model.viewport

                        projectionMatrix =
                            projection width height

                        -- The room itself as one z-sorted list -- the scene's
                        -- own layer entities and every actor's own entities in
                        -- this room (costumed characters *and* objects
                        -- alike, both routed through `actorEntities`/
                        -- `Engine.Actor.toEntity` -- see that function's
                        -- own doc), sorted together by their shared numeric
                        -- sort key -- then `SceneFx`'s own full-screen
                        -- overlay entities, always drawn last.
                        --
                        -- The inventory row (`Engine.Inventory`) goes
                        -- between the two: on top of the room, under the
                        -- screen transitions. It's in screen pixels, not
                        -- room units, hence its own projection.
                        sortedEntities list =
                            list |> List.sortBy Tuple.first |> List.map Tuple.second

                        inventoryEntities =
                            case inventoryAssets model of
                                Just ( _, inventoryTexture ) ->
                                    Inventory.entities (projection (toFloat physicalWidth) (toFloat physicalHeight)) inventoryTexture model.inventory

                                Nothing ->
                                    []

                        entities =
                            sortedEntities
                                (Scene.entitiesWithZOrder projectionMatrix cameraOffset assets.texture ambientLight assets.layerMeshes
                                    ++ List.concatMap (actorEntities projectionMatrix cameraOffset model assets) (Engine.actorsInRoom (Just room.id) model.actors)
                                )
                                ++ inventoryEntities
                                ++ sortedEntities (SceneFx.entitiesWithZOrder projectionMatrix width height model.fx)
                    in
                    [ webglLayer physicalWidth physicalHeight entities ]

                Nothing ->
                    []
            , [ Hud.view scaling model ]
            , renderBalloons model
            , renderHotspots model
            , renderWalkboxes model
            ]
        )


{-| An orthographic projection mapping room-space pixels (top-left
origin, X right, Y down -- the same logical `width`x`height` camera
window `Viewport`/the `Canvas` group already render into) to WebGL clip
space. `bottom`/`top` are swapped from what "top-left origin, Y-down"
would naively suggest (`0` then `height`) specifically to flip Y --
WebGL's own clip space has Y pointing _up_, so without this swap
everything would render upside down relative to the `Canvas`-drawn
actors sharing the same camera-subtracted coordinates. Takes `width`/
`height` as arguments (recomputed each `sceneView` call) rather than
being a fixed top-level constant, now that the camera window itself
resizes with the page.
-}
projection : Float -> Float -> Mat4
projection width height =
    Mat4.makeOrtho2D 0 width height 0


{-| The one WebGL canvas layer, filling its wrapper `div` exactly
(`position: absolute; top:0; left:0`, matching `sceneView`'s own
explicit `width`/`height` on that wrapper) -- `pointer-events: none` so
clicks/hover pass through to the wrapper `div`'s own mouse listeners
(`sceneView` attaches those to the wrapper directly, not this canvas).
`physicalWidth`/`physicalHeight` are the canvas' real backing-buffer
size; `projection` alone (mapping the logical camera window to the whole
clip-space window) is what makes the GPU upscale to fill it, no CSS
`transform: scale(...)` needed. `display: block` avoids the couple of
stray pixels of whitespace a `<canvas>`'s default `display: inline`
leaves below it (`.room__canvas canvas`'s own CSS rule already sets this
via `app.css`, since this canvas is now a descendant of the
`room__canvas`-classed wrapper).
-}
webglLayer : Int -> Int -> List WebGL.Entity -> Html Msg
webglLayer physicalWidth physicalHeight entities =
    WebGL.toHtmlWith
        [ WebGL.alpha True, WebGL.clearColor 0 0 0 0 ]
        [ A.width physicalWidth
        , A.height physicalHeight
        , A.style "position" "absolute"
        , A.style "top" "0"
        , A.style "left" "0"
        , A.style "pointer-events" "none"
        , A.style "display" "block"
        ]
        entities


{-| A sprite sheet's atlas image (`Game/SpriteSheets/<image>`, per its own
`meta.image`), only for the sheet's own frame-rect JSON (`spriteSheetUrl`).
-}
imageUrlFor : SpriteSheet -> String
imageUrlFor spriteSheet =
    "./Game/SpriteSheets/" ++ spriteSheet.image


renderBalloons : PlayingModel -> List (Html Msg)
renderBalloons model =
    let
        room =
            Zipper.current model.rooms

        scaling =
            sceneScalingFor (loadedSceneAssets room.name model)

        translation =
            Viewport.translation model.viewport
    in
    Dict.map (\_ actor -> Actor.renderBalloon scaling model.currentActorId actor translation)
        model.actors
        |> Dict.values


{-| DEBUG: flip off to remove the hotspot-outline overlay below.
-}
debugShowHotspots : Bool
debugShowHotspots =
    True


{-| DEBUG: a thin 1px red border around every current-room actor's real,
absolute hotspot rect (`Actor.absHotspot`) -- lets a click's own target
area be checked visually against where it's actually authored to be,
using the exact same screen-space math `Actor.renderBalloon` already
proves out (`(position - translation) * scaling`). Skips actors with no
real hotspot at all (`Geometry.rectZero`, `Actor.make`'s own default) so
this doesn't draw a stray 0x0 box for every non-interactive actor.
-}
renderHotspots : PlayingModel -> List (Html Msg)
renderHotspots model =
    if not debugShowHotspots then
        []

    else
        let
            room =
                Zipper.current model.rooms

            scaling =
                sceneScalingFor (loadedSceneAssets room.name model)

            translation =
                Viewport.translation model.viewport
        in
        Engine.actorsInRoom (Just room.id) model.actors
            |> List.filter (\actor -> actor.hotspot /= Geometry.rectZero)
            |> List.map (renderHotspot scaling translation)


renderHotspot : Float -> Vec2 -> Actor -> Html Msg
renderHotspot scaling translation actor =
    let
        rect =
            Actor.absHotspot actor

        p =
            Vector2.sub (Vector2.vec2 rect.x rect.y) translation
                |> Vector2.scale scaling
    in
    H.div
        [ A.style "position" "absolute"
        , A.style "left" (String.fromFloat p.x ++ "px")
        , A.style "top" (String.fromFloat p.y ++ "px")
        , A.style "width" (String.fromFloat (rect.width * scaling) ++ "px")
        , A.style "height" (String.fromFloat (rect.height * scaling) ++ "px")
        , A.style "border" "1px solid red"
        , A.style "box-sizing" "border-box"
        , A.style "pointer-events" "none"
        , A.style "z-index" "5"
        ]
        [ H.div
            [ A.style "position" "absolute"
            , A.style "left" "0"
            , A.style "top" "-14px"
            , A.style "color" "red"
            , A.style "background" "rgba(0,0,0,0.6)"
            , A.style "font-size" "11px"
            , A.style "line-height" "13px"
            , A.style "white-space" "nowrap"
            , A.style "padding" "0 2px"
            ]
            [ H.text actor.name ]
        ]


{-| DEBUG: flip off to remove the walkbox/walk-path overlay below.
-}
debugShowWalkboxes : Bool
debugShowWalkboxes =
    True


{-| DEBUG: the current room's real walkboxes (`room.walkboxes`, already
decoded straight into `List Vec2` polygons by `Engine.Walkbox.codec` --
the exact same points `Engine.Actor.walkTo`/`Engine.Pathfinding` are
actually routing through, not a separate re-derivation), outlined in
green, plus
every actor's own remaining walk-leg queue in red -- Phase 4
of the walkbox-pathfinding plan, added so the geometry/route real clicks
produce can be checked by eye, not only via Playwright/unit tests. Also
draws every current-room actor's own `absAnchor` point (a small blue
crosshair, matching the real reference engine's own debug view) -- added
after a live-caught bug (a `define_actor`'d actor's `hotspot` was
authored relative to the wrong reference point, `Engine.Natives`'s own
`define_actor` doc has the full story) made clear how useful seeing the
real anchor point is for checking this kind of thing by eye, not just
the walkbox/hotspot shapes around it. Same screen-space transform
(`(point - translation) * scaling`) `renderHotspot`/`renderBalloon`
already use, so all three line up with what's actually rendered
underneath -- and the same `pointer-events: none` +
`debugShowHotspots`-style plain boolean flip-off precedent.
-}
renderWalkboxes : PlayingModel -> List (Html Msg)
renderWalkboxes model =
    if not debugShowWalkboxes then
        []

    else
        let
            room =
                Zipper.current model.rooms

            scaling =
                sceneScalingFor (loadedSceneAssets room.name model)

            translation =
                Viewport.translation model.viewport

            toScreen p =
                Vector2.sub p translation |> Vector2.scale scaling

            pointsAttr points =
                points
                    |> List.map (\p -> String.fromFloat p.x ++ "," ++ String.fromFloat p.y)
                    |> String.join " "

            walkboxOutlines =
                room.walkboxes
                    |> List.map
                        (\walkbox ->
                            Svg.polygon
                                [ SvgA.points (pointsAttr (List.map toScreen walkbox.polygon))
                                , SvgA.fill "rgba(0, 255, 0, 0.08)"
                                , SvgA.stroke "lime"
                                , SvgA.strokeWidth "1"
                                ]
                                []
                        )

            walkPaths =
                Engine.actorsInRoom (Just room.id) model.actors
                    |> List.filterMap
                        (\actor ->
                            Actor.getWalking actor
                                |> Maybe.map
                                    (\data ->
                                        Svg.polyline
                                            [ SvgA.points (pointsAttr (List.map toScreen (actor.position :: data.target :: data.remaining)))
                                            , SvgA.fill "none"
                                            , SvgA.stroke "red"
                                            , SvgA.strokeWidth "2"
                                            , SvgA.strokeDasharray "4 3"
                                            ]
                                            []
                                    )
                        )

            anchorArmLength =
                5

            anchorMarkers =
                Engine.actorsInRoom (Just room.id) model.actors
                    |> List.map
                        (\actor ->
                            let
                                p =
                                    toScreen (Actor.absAnchor (actorSize model actor) actor)
                            in
                            Svg.g []
                                [ Svg.line
                                    [ SvgA.x1 (String.fromFloat (p.x - anchorArmLength))
                                    , SvgA.y1 (String.fromFloat p.y)
                                    , SvgA.x2 (String.fromFloat (p.x + anchorArmLength))
                                    , SvgA.y2 (String.fromFloat p.y)
                                    , SvgA.stroke "blue"
                                    , SvgA.strokeWidth "1"
                                    ]
                                    []
                                , Svg.line
                                    [ SvgA.x1 (String.fromFloat p.x)
                                    , SvgA.y1 (String.fromFloat (p.y - anchorArmLength))
                                    , SvgA.x2 (String.fromFloat p.x)
                                    , SvgA.y2 (String.fromFloat (p.y + anchorArmLength))
                                    , SvgA.stroke "blue"
                                    , SvgA.strokeWidth "1"
                                    ]
                                    []
                                ]
                        )
        in
        [ Svg.svg
            [ A.style "position" "absolute"
            , A.style "left" "0"
            , A.style "top" "0"
            , A.style "width" "100%"
            , A.style "height" "100%"
            , A.style "pointer-events" "none"
            , A.style "z-index" "6"
            ]
            (walkboxOutlines ++ walkPaths ++ anchorMarkers)
        ]


subscriptions : Model -> Sub Msg
subscriptions model =
    case model of
        Playing _ ->
            Sub.batch [ E.onAnimationFrame AnimationFrame, E.onResize WindowResized ]

        Loading _ ->
            E.onResize WindowResized

        BootFailed _ ->
            E.onResize WindowResized


main : Program () Model Msg
main =
    Browser.element
        { init = init
        , view = view
        , update = update
        , subscriptions = subscriptions
        }
