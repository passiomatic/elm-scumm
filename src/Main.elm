module Main exposing (main)

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Browser
import Browser.Dom
import Browser.Events as E
import Color exposing (Color)
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, SceneId, VerbId, WorldChange(..), inventoryId)
import Engine.Actor as Actor
import Engine.Animation as Animation exposing (Animation)
import Engine.Assets as Assets exposing (LoadStatus)
import Engine.Boot as Boot
import Engine.Direction as Direction exposing (Direction(..))
import Engine.Geometry as Geometry exposing (Rect)
import Engine.Load as Load
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (Scene)
import Engine.SpriteSheet as SpriteSheet exposing (SpriteSheet)
import Fx exposing (Fx)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events.Extra.Mouse as Mouse exposing (Button(..), Event, EventOptions)
import Http
import Hud
import List.Extra as List
import List.Zipper as Zipper exposing (Zipper)
import Math.Matrix4 as Mat4 exposing (Mat4)
import Random
import Set exposing (Set)
import Svg
import Svg.Attributes as SvgA
import Task
import Time exposing (Posix)
import Verb
import Viewport exposing (Viewport)
import WebGL
import WebGL.Texture as GLTexture
import World
import Zak.Helpers
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (Env, State, Value(..))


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
    { armedUseWith : Maybe ActorId
    , verbLine : String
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
    , runLock : Int
    , lastFrameTime : Posix
    , viewport : Viewport
    , windowWidth : Float
    , hud : Rect
    , fx : Fx
    , zakEnv : Env
    , zakState : State

    -- Rendering assets for whichever rooms/costumes have been visited
    -- so far. `scenes` is keyed by `SceneId` (a `Scene` is inherently
    -- room-specific) and `costumeAnimations` by costume name (a rig's
    -- animation list is inherently costume-specific, e.g.
    -- `"DeloresAnimation"`) -- but `spriteSheets`/`glTextures` are keyed
    -- by *sheet name* (`Scene.sheet` / a costume's own
    -- `(List.head animations).sheet`) and shared between the two: a
    -- `SpriteSheet`/`Texture` is identified by its own sheet, not by
    -- whichever room or costume happens to reference it, and real sheet
    -- names never collide across the two uses (no room named
    -- `"Delores"`, no costume sheet named `"Diner"`). The starting
    -- room's `Scene`/`SpriteSheet` are seeded `Loaded` from
    -- `LoadingModel` at `initPlaying` time (its `Texture` is not -- see
    -- `initPlaying`'s own comment); every other room's are fetched
    -- lazily, triggered once its room becomes current (see
    -- `AnimationFrame`'s `requestSceneAssets` call), and Delores's
    -- costume is fetched once at `tryStartPlaying` time (see
    -- `costumeUrl`) -- all cached here so nothing already `Loaded` ever
    -- re-fetches. Split into separate dicts (rather than one
    -- `Dict SceneId (LoadStatus SceneAssets)`) because each stage only
    -- learns its own next key/URL once the previous one has decoded --
    -- `sceneAssetsFor`/`costumeAssetsFor` combine them with
    -- `Assets.map2` on lookup instead of storing them pre-joined.
    , scenes : Dict SceneId (LoadStatus Scene)
    , costumeAnimations : Dict String (LoadStatus (List Animation))
    , spriteSheets : Dict String (LoadStatus SpriteSheet)
    , glTextures : Dict String (LoadStatus GLTexture.Texture)
    }


{-| A room's full renderable bundle -- `Engine.Scene`'s `entitiesBehindActors`/
`entitiesInFrontOfActors` need the decoded geometry, its matching sprite
sheet's frame data, and the loaded WebGL texture those frames crop from,
all three together.
-}
type alias SceneAssets =
    { scene : Scene
    , spriteSheet : SpriteSheet
    , texture : GLTexture.Texture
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
sceneAssetsFor : SceneId -> PlayingModel -> LoadStatus SceneAssets
sceneAssetsFor roomId model =
    case Dict.get roomId model.scenes |> Maybe.withDefault Assets.NotAsked of
        Assets.Loaded scene ->
            Assets.map2 (SceneAssets scene)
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
loadedSceneAssets : SceneId -> PlayingModel -> Maybe SceneAssets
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


{-| Fetches a sheet's `SpriteSheet` frame data if `model.spriteSheets`
doesn't already have it `Loading`/`Loaded`/`Failed` -- shared by both the
scene cascade (`requestSceneAssets`) and the costume cascade
(`CostumeAnimationsReceived`'s handler), since a `SpriteSheet` is
identified purely by its own sheet name, not by whichever room/costume
triggered the fetch.
-}
requestSpriteSheet : String -> PlayingModel -> ( PlayingModel, Cmd Msg )
requestSpriteSheet sheet model =
    let
        ( newSpriteSheets, cmd ) =
            Assets.request sheet
                model.spriteSheets
                (\_ -> Assets.fetchJson (spriteSheetUrl sheet) SpriteSheet.codec (SpriteSheetReceived sheet))
    in
    ( { model | spriteSheets = newSpriteSheets }, cmd )


{-| Fetches a sheet's atlas `Texture` (via its already-decoded
`SpriteSheet`'s own `image` field) if `model.glTextures` doesn't already
have it -- same sharing reasoning as `requestSpriteSheet`.
-}
requestTexture : String -> SpriteSheet -> PlayingModel -> ( PlayingModel, Cmd Msg )
requestTexture sheet spriteSheet model =
    let
        ( newTextures, cmd ) =
            Assets.request sheet
                model.glTextures
                (\_ -> Assets.fetchTexture (imageUrlFor spriteSheet) (GLTextureReceived sheet))
    in
    ( { model | glTextures = newTextures }, cmd )


{-| Fetches every distinct real costume any actor currently references
(`Actor.costumeName`, off each one's own `zakBehavior`/`currentCostume`)
that `model.costumeAnimations` doesn't already have `Loading`/`Loaded`/
`Failed` -- a no-op otherwise (`Assets.request`'s own idempotency, the
same "safe to call every frame" shape `requestSceneAssets` already
relies on), so this is called both once at `tryStartPlaying` (when
`costumeAnimations` starts empty, fetching every actor's own
`default_costume`) and every frame thereafter (see `AnimationFrame`) --
the latter is what makes a brand-new name `Actor.set_costume` references
for the first time actually get fetched, since nothing else re-checks
this once the game is already `Playing`.
-}
requestCostumeAssets : PlayingModel -> ( PlayingModel, Cmd Msg )
requestCostumeAssets model =
    Dict.values model.actors
        |> List.filterMap (Actor.costumeName model.zakState)
        |> List.unique
        |> (\costumeNames -> requestCostumes costumeNames model)


{-| The actual per-name fetch loop `requestCostumeAssets` runs, factored
out so `tryStartPlaying`/`BootingModel` can request a costume list read
directly off boot's own still-unapplied `changes` (see `BootingModel`'s
own doc) -- at that point nothing has been added to `model.actors` yet,
so `requestCostumeAssets`'s own `Dict.values model.actors` scan would
find nothing.
-}
requestCostumes : List String -> PlayingModel -> ( PlayingModel, Cmd Msg )
requestCostumes costumeNames model =
    let
        ( newCostumeAnimations, cmds ) =
            List.foldl
                (\name ( statuses, accumCmds ) ->
                    let
                        ( newStatuses, cmd ) =
                            Assets.request name statuses (\_ -> Assets.fetchJson (costumeUrl name) Animation.codec (CostumeAnimationsReceived name))
                    in
                    ( newStatuses, cmd :: accumCmds )
                )
                ( model.costumeAnimations, [] )
                costumeNames
    in
    ( { model | costumeAnimations = newCostumeAnimations }, Cmd.batch cmds )


{-| Fetches a room's `Scene` if `model.scenes` doesn't already have it
`Loading`/`Loaded`/`Failed` -- a no-op otherwise, so this is safe to call
every time a room becomes current (see `AnimationFrame`) without ever
re-fetching an already-visited room. Also re-checks the two later
stages as a safety net for the starting room specifically (pre-seeded
`Loaded` by `initPlaying` without ever going through `SceneReceived`'s
own handler, which is what normally triggers them) -- see
`SceneReceived`'s own doc.
-}
requestSceneAssets : SceneId -> PlayingModel -> ( PlayingModel, Cmd Msg )
requestSceneAssets roomId model =
    let
        ( newScenes, sceneCmd ) =
            Assets.request roomId
                model.scenes
                (\id -> Assets.fetchJson (sceneUrl id) Scene.codec (SceneReceived id))

        modelWithScene =
            { model | scenes = newScenes }

        -- Deliberately re-checked here every time, not just triggered
        -- once from `SceneReceived`'s own handler: a room's `Scene` can
        -- already be `Loaded` the very first time this runs (the
        -- starting room, seeded by `initPlaying`) without its
        -- `SpriteSheet` fetch ever having actually fired yet -- relying
        -- on `SceneReceived` alone to cascade into it would silently
        -- never fetch the starting room's own sprite sheet/texture at
        -- all, since that message only ever arrives once, during
        -- `Loading`, before `model.scenes` (this dict) even exists.
        maybeScene =
            case Dict.get roomId newScenes of
                Just (Assets.Loaded scene) ->
                    Just scene

                _ ->
                    Nothing

        ( modelWithSpriteSheet, spriteSheetCmd ) =
            case maybeScene of
                Just scene ->
                    requestSpriteSheet scene.sheet modelWithScene

                Nothing ->
                    ( modelWithScene, Cmd.none )

        -- Same reasoning one stage further out: the starting room's
        -- `SpriteSheet` is also pre-seeded `Loaded`, so its atlas
        -- `Texture` fetch has to be triggered from here too, not solely
        -- from `SpriteSheetReceived`'s handler.
        ( modelWithTexture, textureCmd ) =
            case maybeScene of
                Just scene ->
                    case Dict.get scene.sheet modelWithSpriteSheet.spriteSheets of
                        Just (Assets.Loaded spriteSheet) ->
                            requestTexture scene.sheet spriteSheet modelWithSpriteSheet

                        _ ->
                            ( modelWithSpriteSheet, Cmd.none )

                Nothing ->
                    ( modelWithSpriteSheet, Cmd.none )
    in
    ( modelWithTexture, Cmd.batch [ sceneCmd, spriteSheetCmd, textureCmd ] )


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


setFx : Fx -> PlayingModel -> PlayingModel
setFx fx model =
    { model | fx = fx }


type Model
    = Loading LoadingModel
    | Booting BootingModel
    | Playing PlayingModel
    | BootFailed String


{-| Several independent HTTP fetches have to all land before there's
enough to build a `PlayingModel` at all: the starting room's real
geometry (`Engine.Scene`, decoded from `sceneUrl startingSceneId`) and its
real sprite-sheet frame data (`Engine.SpriteSheet`, needed to render that
geometry at all), and every real `.zak` behavior source (`zakSources`,
one per `Engine.Boot.sourceUrls`, in that same order) -- `tryStartPlaying`
only actually starts the game once all of them are `Loaded`. Only
`dinerScene`/`dinerSpriteSheet` concern `startingSceneId` specifically --
every _other_ room's `Scene`/`SpriteSheet` is fetched later, lazily, once
it's actually entered (`PlayingModel.scenes`/`.spriteSheets`,
`requestSceneAssets`).

No save data is fetched at boot anymore -- `game/init.json` used to be
(its every entry was already stale: actor ids from the removed `TestRoom`,
`"$Hero"` predating the real `Delores` rename, `SaveGame.restore`'s own
"unmatched id survives untouched" semantics meant it never actually
overrode anything for a _live_ actor either) -- `Actor.objectActors`
(scene geometry) plus whatever `Engine.Boot.attachBehaviors` creates by
running Zak (real, scripted actors like Delores/Coroner -- see
`Engine.Natives.defineActor`'s own doc) together build every actor
`PlayingModel` starts with; there's no hand-authored `World.actors` list
at all anymore. `SaveGame.elm` itself stays, unused for now, real
scaffolding for a future actual save/load feature rather than removed
outright.

-}
type alias LoadingModel =
    { message : String
    , dinerScene : LoadStatus Scene
    , dinerSpriteSheet : LoadStatus SpriteSheet
    , zakSources : List (LoadStatus String)
    , windowWidth : Float
    , randomSeedMillis : Int
    }


{-| Sits between `Loading` and `Playing`: the boot script has already run
(`changes` is its full, still-*unapplied* `WorldChange` list -- see
`tryStartPlaying`), so every actor it will create and the costume each
one references (`neededCostumes`, read directly off each `CreateActor`
change's own table, not off `model.actors` -- nothing in `changes` has
been applied yet, so no boot-created actor exists in `model.actors` at
this point at all) are already known. `tryFinishBooting` (checked after
every artwork-arrival `Msg`, the same "keep checking, only proceed once
everything's `Loaded`" shape `tryStartPlaying` itself uses) waits for
every one of those costumes *and* the starting room's own atlas texture
(`model.glTextures`, requested here too -- unlike every other room's,
which stays lazy-on-visit, see `initPlaying`'s own comment) before
finally applying `changes` and becoming `Playing`. This is what makes
`Actor.placeIntoRoom`'s anchor math (`Main.elm`'s `actorSize`) correct
the first time: nothing is ever placed against a costume size of
`vec2 0 0` and corrected later, `ActorPlaceAt` (and the `ChangeRoom`
door-arrival codepath, which is how Delores herself gets placed) simply
doesn't run until the size it needs is already real.
-}
type alias BootingModel =
    { model : PlayingModel
    , changes : List WorldChange
    , neededCostumes : List String
    }


{-| The room the game boots directly into -- matches `World.startupScript`'s
own `ChangeRoom Actor.heroId "MainStreetDoor"`.
-}
startingSceneId : SceneId
startingSceneId =
    "Diner"


{-| A room's real geometry -- fetched over HTTP, unlike `Engine.Boot`'s
own compiled-in Zak _behavior_ sources (a separate, later "Web loading
strategy" piece per `design/Engine Implementation.md`): this is real,
sizeable data naturally suited to the async-fetch channel that already
exists here. Every room's `Scene` lives at this same `Game/<id>.json`
path, matching `Diner.json`/`MainStreet.json`/`AStreet.json` today.
-}
sceneUrl : SceneId -> String
sceneUrl sceneId =
    "./Game/" ++ sceneId ++ ".json"


{-| A sprite sheet's frame data -- fetched the same way `Tools/
SceneStudio.elm` already does (`"./Game/SpriteSheets/" ++ scene.sheet ++
".json"`), needed to render a `Scene`'s geometry at all (frame name ->
pixel rect). Takes the sheet _name_ (`Scene.sheet`), not a room id --
they happen to match for every real room so far, but aren't the same
concept. Nested under `Game/`, same as every other real game asset
(`sceneUrl`/`costumeUrl`) -- grouping every game-specific resource under
one folder so a future multi-game setup can swap the whole thing out by
pointing at a different `Game/`-shaped directory instead.
-}
spriteSheetUrl : String -> String
spriteSheetUrl sheetName =
    "./Game/SpriteSheets/" ++ sheetName ++ ".json"


{-| A costume's full animation rig -- matches Delores's own real
`default_costume = "DeloresAnimation"` (`Game/Boot.zak`), which names
`Game/Animation/DeloresAnimation.json` directly, the same convention
`sceneUrl`/`spriteSheetUrl` already use for a room's own JSON.
-}
costumeUrl : String -> String
costumeUrl name =
    "./Game/Animation/" ++ name ++ ".json"


init : () -> ( Model, Cmd Msg )
init () =
    ( Loading
        { message = "Loading game..."
        , dinerScene = Assets.Loading
        , dinerSpriteSheet = Assets.Loading
        , zakSources = List.map (always Assets.Loading) Boot.sourceFiles
        , windowWidth = defaultWindowWidth
        , randomSeedMillis = 0
        }
    , Cmd.batch
        (getWindowWidth
            :: Task.perform GotRandomSeed Time.now
            :: Assets.fetchJson (sceneUrl startingSceneId) Scene.codec (SceneReceived startingSceneId)
            :: Assets.fetchJson (spriteSheetUrl startingSceneId) SpriteSheet.codec (SpriteSheetReceived startingSceneId)
            :: List.indexedMap
                (\index name -> Assets.fetchText (Boot.sourceUrl name) (ZakSourceReceived index))
                Boot.sourceFiles
        )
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


initPlaying : Float -> Scene -> SpriteSheet -> Dict String String -> PlayingModel
initPlaying windowWidth dinerScene dinerSpriteSheet sourceTexts =
    let
        ( zakEnv, zakState ) =
            Interpreter.initialWorld (Dict.union Natives.natives (Dict.union Actor.natives (Boot.natives sourceTexts)))

        -- A placeholder viewport only -- the initial `ChangeRoom`
        -- `tryStartPlaying` builds once boot picks a `currentActorId` (the
        -- very first `pendingChanges` entry, processed on the first
        -- `AnimationFrame`) immediately re-inits this for real via
        -- `applyChangesHelp`'s `ChangeRoom` branch. Still worth getting
        -- right rather than reaching for `default*`: `dinerScene` is
        -- already the real Diner `Scene` right here, so there's no reason
        -- to flash the wrong aspect ratio for even one frame.
        scaling =
            toFloat dinerScene.roomScale

        height =
            dinerScene.size.y

        width =
            canvasWidthFor windowWidth scaling
    in
    { armedUseWith = Nothing
    , verbLine = ""
    , rooms = World.rooms dinerScene
    , actors = Dict.empty
    , currentActorId = Nothing

    -- , signals = Set.empty
    , pendingChanges = []
    , runLock = 0
    , lastFrameTime = Time.millisToPosix 0
    , viewport = Viewport.init width height width height
    , windowWidth = windowWidth
    , hud = Hud.init width height
    , fx = Fx.none
    , zakEnv = zakEnv
    , zakState = zakState
    , scenes = Dict.singleton dinerScene.name (Assets.Loaded dinerScene)
    , spriteSheets = Dict.singleton dinerScene.sheet (Assets.Loaded dinerSpriteSheet)
    , costumeAnimations = Dict.empty

    -- Deliberately NOT seeded `Loaded` here, unlike `scenes`/`spriteSheets`
    -- above: the starting room's atlas `Texture` loads lazily through the
    -- exact same `requestSceneAssets` mechanism every other room's does
    -- (it notices `dinerScene.sheet`'s `SpriteSheet` is already `Loaded`
    -- from the very first `AnimationFrame` and fetches the texture right
    -- then) -- no special-casing needed for "the first room's texture,"
    -- at the cost of one brief loading flash on boot, same as any other
    -- room's first visit. Delores's own costume is fetched separately,
    -- once, right after this model is built -- see `tryStartPlaying`.
    , glTextures = Dict.empty
    }


type Msg
    = AnimationFrame Posix
    | MouseClicked Event
    | MouseMoved Event
    | SceneReceived SceneId (Result Http.Error Scene)
    | CostumeAnimationsReceived String (Result Http.Error (List Animation))
    | SpriteSheetReceived String (Result Http.Error SpriteSheet)
    | GLTextureReceived String (Result GLTexture.Error GLTexture.Texture)
    | ZakSourceReceived Int (Result Http.Error String)
    | GotWindowWidth Float
    | GotRandomSeed Posix
    | WindowResized Int Int


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case model of
        Loading _ ->
            loadingUpdate msg model

        Booting booting ->
            bootingUpdate msg booting

        Playing model_ ->
            let
                ( newModel, newMsg ) =
                    playingUpdate msg model_
            in
            ( Playing newModel, newMsg )

        BootFailed _ ->
            ( model, Cmd.none )


loadingUpdate : Msg -> Model -> ( Model, Cmd Msg )
loadingUpdate msg model =
    case ( msg, model ) of
        ( SceneReceived roomId (Ok scene), Loading loading ) ->
            tryStartPlaying { loading | dinerScene = Assets.Loaded scene }

        ( SceneReceived roomId (Err e), Loading _ ) ->
            ( BootFailed ("Oops! Error while loading " ++ sceneUrl roomId), Cmd.none )

        ( SpriteSheetReceived roomId (Ok spriteSheet), Loading loading ) ->
            tryStartPlaying { loading | dinerSpriteSheet = Assets.Loaded spriteSheet }

        ( SpriteSheetReceived roomId (Err e), Loading _ ) ->
            ( BootFailed ("Oops! Error while loading " ++ spriteSheetUrl roomId), Cmd.none )

        ( ZakSourceReceived index (Ok source), Loading loading ) ->
            tryStartPlaying { loading | zakSources = List.setAt index (Assets.Loaded source) loading.zakSources }

        ( ZakSourceReceived index (Err e), Loading _ ) ->
            let
                url =
                    List.getAt index Boot.sourceFiles |> Maybe.map Boot.sourceUrl |> Maybe.withDefault "a .zak source"
            in
            ( BootFailed ("Oops! Error while loading " ++ url), Cmd.none )

        ( GotWindowWidth width, Loading loading ) ->
            ( Loading { loading | windowWidth = width }, Cmd.none )

        ( GotRandomSeed time, Loading loading ) ->
            ( Loading { loading | randomSeedMillis = Time.posixToMillis time }, Cmd.none )

        ( WindowResized width _, Loading loading ) ->
            ( Loading { loading | windowWidth = toFloat width }, Cmd.none )

        _ ->
            ( model, Cmd.none )


{-| `Booting`'s own `update` -- thin on purpose. Every artwork-arrival
`Msg` (`CostumeAnimationsReceived`/`SpriteSheetReceived`/`GLTextureReceived`)
is handled by `playingUpdate` completely unchanged (same dict-insert
logic `Playing` itself uses, since `BootingModel.model` *is* a
`PlayingModel`), then `tryFinishBooting` checks whether that was the
last piece. Safe to run after *any* `Msg`, not just those three --
`Booting`'s own `view` renders no canvas/mouse handlers at all (see
`view`), so nothing else (`AnimationFrame`, `MouseClicked`, ...) can
actually reach here in practice (confirmed via `subscriptions`, which
only turns on `onAnimationFrame` once `Playing`).
-}
bootingUpdate : Msg -> BootingModel -> ( Model, Cmd Msg )
bootingUpdate msg booting =
    let
        ( newModel, cmd ) =
            playingUpdate msg booting.model

        ( finalModel, finishCmd ) =
            tryFinishBooting { booting | model = newModel }
    in
    ( finalModel, Cmd.batch [ cmd, finishCmd ] )


{-| Only actually runs boot once every independent fetch has landed
(`loading.dinerScene`, `loading.dinerSpriteSheet`, and every entry of
`loading.zakSources`) -- otherwise just keeps waiting, whichever ones
arrived first. Any `Failed` here is a genuine stop, not a silent hang --
these are the one-time core assets everything else depends on, so there's
nothing useful left to wait for.

Deliberately does *not* apply boot's own `changes` yet, nor transition to
`Playing` -- see `BootingModel`'s own doc for why (in short: every
`WorldChange` boot produced, including every `ActorPlaceAt`, needs the
costume/texture data it depends on to already be real, not fetched
after the fact).
-}
tryStartPlaying : LoadingModel -> ( Model, Cmd Msg )
tryStartPlaying loading =
    case
        ( Assets.map2 Tuple.pair loading.dinerScene loading.dinerSpriteSheet
        , Assets.allLoaded loading.zakSources
        )
    of
        ( Assets.Loaded ( dinerScene, dinerSpriteSheet ), Just zakSources ) ->
            let
                -- `zakSources` is positional (same order as `Boot.sourceFiles`,
                -- `ZakSourceReceived`'s own index) -- zipped by short name here
                -- since that's what `import(...)` calls resolve against, not
                -- by position. Computed before `initPlaying` (not just for
                -- `attachBehaviors`, below): `initPlaying` seeds `import`
                -- itself into the world it builds, and only ever runs once
                -- every `.zak` source has already loaded (this very `case`
                -- guard), so there's no timing gap to work around -- `import`
                -- is just one more native in the same `natives` dict
                -- `Natives.natives`/`Actor.natives` already go through.
                sourceTexts =
                    List.map2 Tuple.pair Boot.sourceFiles zakSources |> Dict.fromList

                modelWithActors =
                    initPlaying loading.windowWidth dinerScene dinerSpriteSheet sourceTexts
                        |> (\model ->
                                { model
                                    | actors = Actor.objectActors dinerScene.name dinerScene
                                    , zakState = reseedZakState loading.randomSeedMillis model.zakState
                                }
                           )

                -- `changes` stays completely unapplied here -- `bootedModel`
                -- only picks up what `attachBehaviors` itself resolved
                -- (`actors`/`rooms`/`state`, i.e. Zak behavior scripts
                -- attached to *already-existing* actors/rooms, not anything
                -- `changes` will still create). See `BootingModel`'s own doc.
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

                                _ =
                                    Debug.log "Zak boot error (a .zak source failed to parse/run; continuing as if it defined nothing)" message
                            in
                            ( modelWithActors, [] )

                -- Every costume any `CreateActor` in `changes` will need --
                -- read straight off that change's own table (`value`, the
                -- exact table `define_actor(name, {..., default_costume =
                -- "...", ...})` passed), via the same `Actor.costumeName`
                -- runtime already uses -- no need to apply anything first.
                -- `bootedModel.zakState` already has every table `changes`
                -- references sitting in its heap (boot already finished
                -- running to produce `changes` in the first place), so
                -- resolving `default_costume` off it here is safe.
                neededCostumes =
                    changes
                        |> List.filterMap
                            (\change ->
                                case change of
                                    CreateActor id value ->
                                        Actor.costumeName bootedModel.zakState (Actor.make id id |> Actor.setZakBehavior value)

                                    _ ->
                                        Nothing
                            )
                        |> List.unique

                ( modelWithCostumesRequested, costumeCmd ) =
                    requestCostumes neededCostumes bootedModel

                -- The starting room's own atlas texture -- unlike every
                -- other room's (lazy, on-visit, see `initPlaying`'s own
                -- comment), this one needs to be ready *before* `Playing`
                -- too: it's real "known artwork" the same way a costume is.
                ( modelWithTextureRequested, textureCmd ) =
                    requestTexture dinerScene.sheet dinerSpriteSheet modelWithCostumesRequested
            in
            ( Booting { model = modelWithTextureRequested, changes = changes, neededCostumes = neededCostumes }
            , Cmd.batch [ costumeCmd, textureCmd ]
            )

        _ ->
            ( Loading loading, Cmd.none )


{-| Checked after every artwork-arrival `Msg` while `Booting` (see
`bootingUpdate`) -- the same "keep checking, only proceed once
everything's `Loaded`" shape `tryStartPlaying` itself uses for the core
boot assets. `Failed` anywhere is a genuine stop (`BootFailed`), not a
silent hang -- same reasoning as `tryStartPlaying`'s own core-asset gate.
-}
tryFinishBooting : BootingModel -> ( Model, Cmd Msg )
tryFinishBooting booting =
    let
        model =
            booting.model

        roomStatus =
            sceneAssetsFor startingSceneId model

        costumeStatuses =
            List.map (\name -> costumeAssetsFor name model) booting.neededCostumes

        failureMessage status =
            case status of
                Assets.Failed message ->
                    Just message

                _ ->
                    Nothing
    in
    case failureMessage roomStatus of
        Just message ->
            ( BootFailed message, Cmd.none )

        Nothing ->
            case List.filterMap failureMessage costumeStatuses |> List.head of
                Just message ->
                    ( BootFailed message, Cmd.none )

                Nothing ->
                    case ( roomStatus, Assets.allLoaded costumeStatuses ) of
                        ( Assets.Loaded _, Just _ ) ->
                            finishBooting booting

                        _ ->
                            ( Booting booting, Cmd.none )


{-| Everything `tryStartPlaying` used to do once costumes were merely
*requested* -- now run only once they (and the starting room's texture)
are actually `Loaded`, via `tryFinishBooting`. Applying `changes` here,
for the first and only time, is what makes every `ActorPlaceAt`'s
`actorSize` (and the later `ChangeRoom` door-arrival placement, e.g.
Delores's own) resolve against real data instead of `vec2 0 0`.
-}
finishBooting : BootingModel -> ( Model, Cmd Msg )
finishBooting booting =
    let
        -- `dt = 0` is fine here -- nothing boot-time produces depends on
        -- elapsed time (no `Wait`, no animation timing), and
        -- `booting.model.runLock` is fresh (`0`), so `applyChangesHelp`'s
        -- own top guard never blocks this call.
        afterBoot =
            applyChangesHelp 0 booting.changes booting.model

        -- The initial `pendingChanges` -- built *here*, after boot's own
        -- changes have actually been applied, not seeded as a static
        -- constant back in `initPlaying` (the old `World.startupScript`
        -- did that, hardcoding *which actor* via `Actor.heroId`;
        -- `applyChangesHelp`'s own base case unconditionally clears
        -- `pendingChanges` once its own `changes` argument drains, which
        -- is exactly why this can't be seeded any earlier and survive the
        -- `applyChangesHelp` call above). `afterBoot.currentActorId` is
        -- whatever `Actor.select` (called from `Boot.zak`'s own `main()`)
        -- just landed via the `SelectActor` branch.
        newModel =
            case afterBoot.currentActorId of
                Just actorId ->
                    { afterBoot | pendingChanges = [ ChangeRoom actorId World.startupDoor ] }

                Nothing ->
                    let
                        _ =
                            Debug.log "Zak boot warning" "main() never called Actor.select -- no actor is placed in the starting room"
                    in
                    afterBoot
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
                -- froze Fx.blindsUp fully "closed" forever, since its own
                -- 0.4s duration is instantly blown through in one huge
                -- step -- see Fx.update -- and sent every dt-driven actor
                -- update just as far out); a backgrounded tab resuming
                -- later would hit the same problem for the same reason.
                dt =
                    min (1 / 15) (toFloat (Time.posixToMillis time - Time.posixToMillis model.lastFrameTime) / 1000)

                room =
                    Zipper.current model.rooms

                actors =
                    Engine.actorsInRoom (Just room.name) model.actors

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
                                            { updatedActor | zOrder = Actor.actorZOrder room.size.y y }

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
                        |> Fx.update dt
                        |> applyChanges dt
                        |> Viewport.update dt (actorSize model)
                        |> tickZak dt

                -- Whichever room is current after this tick's `ChangeRoom`
                -- (if any) gets its `Scene`/`SpriteSheet` requested if it
                -- doesn't have them yet -- a no-op (`Cmd.none`, unchanged
                -- dict) for a room already `Loading`/`Loaded`, so calling
                -- this every frame is cheap and never re-fetches. This is
                -- what makes entering a not-yet-visited room lazily fetch
                -- its rendering assets, instead of every room needing to
                -- be fetched upfront like `initPlaying` still does for
                -- the starting room.
                ( modelWithSceneAssetsRequested, sceneAssetsCmd ) =
                    requestSceneAssets (Zipper.current newModel.rooms).name newModel

                -- Cheap/no-op unless some actor's resolved costume name
                -- (its own `default_costume`, or a fresh `Actor.set_costume`
                -- override this very tick) isn't already being fetched --
                -- see `requestCostumeAssets`'s own doc for why this has to
                -- be checked every frame, not just once at boot.
                ( modelWithAssetsRequested, costumeAssetsCmd ) =
                    requestCostumeAssets modelWithSceneAssetsRequested
            in
            ( { modelWithAssetsRequested | lastFrameTime = time }
            , Cmd.batch [ sceneAssetsCmd, costumeAssetsCmd ]
            )

        MouseMoved event ->
            let
                room =
                    Zipper.current model.rooms

                roomPoint =
                    toRoomPoint event.offsetPos (sceneScalingFor (loadedSceneAssets room.name model)) model.viewport

                foundActors =
                    -- Rough check with HUD geometry first
                    if Geometry.isPointInside roomPoint model.hud then
                        Engine.inventory model.actors

                    else
                        Engine.actorsInRoom (Just room.name) model.actors
            in
            case Actor.findAt roomPoint foundActors of
                target :: _ ->
                    -- Found an actor under the cursor -- the label previews
                    -- whichever verb a left-click would actually run: the
                    -- armed "use X with" item if one is held, otherwise the
                    -- target's own resolved default verb.
                    let
                        ( verbId, noun2 ) =
                            case model.armedUseWith of
                                Just itemId ->
                                    ( Verb.use_with, Just itemId )

                                Nothing ->
                                    ( Actor.defaultVerb target model.zakState, Nothing )
                    in
                    ( { model
                        | verbLine = Verb.line verbId noun2 model.actors ++ " " ++ target.name
                      }
                    , Cmd.none
                    )

                [] ->
                    -- Nothing under the cursor -- no verb bar means no verb
                    -- to preview, except a still-armed "use X with" item,
                    -- which stays visible as a reminder until it's used.
                    case model.armedUseWith of
                        Just itemId ->
                            ( { model | verbLine = Verb.line Verb.use_with (Just itemId) model.actors }
                            , Cmd.none
                            )

                        Nothing ->
                            ( { model | verbLine = "" }
                            , Cmd.none
                            )

        MouseClicked event ->
            let
                room =
                    Zipper.current model.rooms

                roomPoint =
                    toRoomPoint event.offsetPos (sceneScalingFor (loadedSceneAssets room.name model)) model.viewport

                ( inInventory, foundActors ) =
                    -- Rough check with HUD geometry first
                    if Geometry.isPointInside roomPoint model.hud then
                        ( True, Engine.inventory model.actors )

                    else
                        ( False, Engine.actorsInRoom (Just room.name) model.actors )
            in
            -- Don't start another script if we still consuming
            --    changes from previous run
            if List.isEmpty model.pendingChanges then
                case Actor.findAt roomPoint foundActors of
                    target :: _ ->
                        -- Found a clicked actor
                        if event.button == SecondButton then
                            -- Right-click always resolves to a look -- the
                            -- popup verb list this would normally open (the
                            -- real engine's `openVerbsFor`) is deferred.
                            let
                                ( changes, newZakState ) =
                                    execSentence Verb.look_at target Nothing model
                            in
                            ( { model | pendingChanges = changes, zakState = newZakState }
                            , Cmd.none
                            )

                        else
                            case model.armedUseWith of
                                Nothing ->
                                    let
                                        verb =
                                            Actor.defaultVerb target model.zakState
                                    in
                                    if inInventory && verb == Verb.use then
                                        -- Arm "use X with..." -- the next
                                        -- click, on any target, uses this
                                        -- item with it.
                                        ( { model
                                            | armedUseWith = Just target.id
                                            , verbLine = Verb.line Verb.use_with (Just target.id) model.actors
                                          }
                                        , Cmd.none
                                        )

                                    else
                                        let
                                            ( changes, newZakState ) =
                                                execSentence verb target Nothing model
                                        in
                                        ( { model | pendingChanges = changes, zakState = newZakState }
                                        , Cmd.none
                                        )

                                Just itemId ->
                                    -- Consume the armed item against this
                                    -- target, then un-arm -- otherwise, with
                                    -- no verb bar left to reset it, every
                                    -- click afterward would stay stuck in
                                    -- "use X with" mode forever.
                                    let
                                        ( changes, newZakState ) =
                                            execSentence Verb.use_with target (Just itemId) model
                                    in
                                    ( { model | pendingChanges = changes, zakState = newZakState, armedUseWith = Nothing }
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

        SceneReceived roomId (Ok scene) ->
            -- Records the result, then immediately triggers the next
            -- stage itself (`requestSpriteSheet`) -- `requestSceneAssets`
            -- (called every `AnimationFrame`) *also* re-checks this as a
            -- safety net for the one case that never goes through this
            -- handler at all (the starting room, pre-seeded `Loaded` by
            -- `initPlaying`) -- `Assets.request` is idempotent, so
            -- triggering from both places is safe, never a double-fetch.
            requestSpriteSheet scene.sheet { model | scenes = Dict.insert roomId (Assets.Loaded scene) model.scenes }

        SceneReceived roomId (Err _) ->
            ( { model | scenes = Dict.insert roomId (Assets.Failed ("Oops! Error while loading " ++ sceneUrl roomId)) model.scenes }
            , Cmd.none
            )

        CostumeAnimationsReceived name (Ok animations) ->
            -- Same shape as `SceneReceived`'s `Ok` case -- record, then
            -- trigger the next stage. Unlike scenes, there's no per-frame
            -- re-check for costumes (no "which costume is current"
            -- concept exists yet), so this handler triggering the next
            -- stage itself is the *only* thing that advances a costume
            -- past its first stage -- not just a safety net.
            let
                modelWithAnimations =
                    { model | costumeAnimations = Dict.insert name (Assets.Loaded animations) model.costumeAnimations }
            in
            case List.head animations |> Maybe.map .sheet of
                Just sheet ->
                    requestSpriteSheet sheet modelWithAnimations

                Nothing ->
                    ( modelWithAnimations, Cmd.none )

        CostumeAnimationsReceived name (Err _) ->
            ( { model | costumeAnimations = Dict.insert name (Assets.Failed ("Oops! Error while loading costume " ++ name)) model.costumeAnimations }
            , Cmd.none
            )

        SpriteSheetReceived sheet (Ok spriteSheet) ->
            -- Same reasoning as `SceneReceived`'s `Ok` case above.
            requestTexture sheet spriteSheet { model | spriteSheets = Dict.insert sheet (Assets.Loaded spriteSheet) model.spriteSheets }

        SpriteSheetReceived sheet (Err _) ->
            ( { model | spriteSheets = Dict.insert sheet (Assets.Failed ("Oops! Error while loading sprite sheet " ++ sheet)) model.spriteSheets }
            , Cmd.none
            )

        GLTextureReceived sheet (Ok texture) ->
            ( { model | glTextures = Dict.insert sheet (Assets.Loaded texture) model.glTextures }
            , Cmd.none
            )

        GLTextureReceived sheet (Err _) ->
            ( { model | glTextures = Dict.insert sheet (Assets.Failed ("Oops! Error while loading atlas texture for " ++ sheet)) model.glTextures }
            , Cmd.none
            )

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
execSentence : VerbId -> Actor -> Maybe ActorId -> PlayingModel -> ( List WorldChange, State )
execSentence verb target noun2 model =
    case target.zakBehavior of
        Just targetValue ->
            let
                noun2Value =
                    noun2
                        |> Maybe.andThen (\id -> Actor.get id model.actors)
                        |> Maybe.andThen .zakBehavior
                        |> Maybe.withDefault VNil
            in
            Actor.callGlobal "_on_object_clicked" [ VString verb, targetValue, noun2Value ] model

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
currently-suspended Zak thread by one scheduler step (same as
`Tools/ZakRunner.elm`'s own `Tick` handler), then drains and applies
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

Per-thread runtime errors from a bad resume are silently dropped, same
as `ZakRunner`'s own choice and for the same reason — nothing here has
a second, parallel error channel to surface them through yet.

-}
tickZak : Float -> PlayingModel -> PlayingModel
tickZak dt model =
    let
        freshState =
            Actor.refreshLiveState model.actors model.zakState

        ( state1, _ ) =
            Interpreter.tick dt freshState

        ( effects, state2 ) =
            Interpreter.drainEffects state1

        changes =
            List.filterMap Load.toWorldChange effects
    in
    { model | zakState = state2, pendingChanges = model.pendingChanges ++ changes }


applyChangesHelp : Float -> List WorldChange -> PlayingModel -> PlayingModel
applyChangesHelp dt changes model =
    if model.runLock > 0 then
        -- Save changes for next frame
        { model | pendingChanges = changes }

    else
        case changes of
            change :: rest ->
                case change of
                    ActorSay actorId text ->
                        let
                            newActors =
                                Engine.updateActor actorId (Actor.setBalloon text) model.actors
                        in
                        applyChangesHelp dt rest { model | actors = newActors }

                    ActorPickUp itemId ->
                        let
                            newActors =
                                Engine.updateActor itemId
                                    (\a ->
                                        let
                                            itemsCount =
                                                Engine.inventory model.actors
                                                    |> List.length

                                            newPosition =
                                                Hud.nextItemPosition model.hud itemsCount
                                        in
                                        -- Set new item position so we mantain insert order
                                        --   and we can keep clicking within inventory too
                                        a
                                            |> Actor.setRoom inventoryId
                                            |> Actor.setPosition newPosition
                                    )
                                    model.actors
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

                    ChangeRoom actorId doorId ->
                        let
                            door =
                                Actor.getSafe doorId model.actors

                            -- Captured before `room` below is reassigned to
                            -- the destination scene -- `runExit` needs to
                            -- fire on the scene actually being left, not on
                            -- wherever we're headed.
                            oldRoom =
                                Zipper.current model.rooms
                        in
                        case door.roomId of
                            Just roomId ->
                                case Scene.find roomId model.rooms of
                                    Just newRooms ->
                                        let
                                            room =
                                                Zipper.current newRooms

                                            scaling =
                                                sceneScalingFor (loadedSceneAssets roomId model)

                                            height =
                                                canvasHeightFor (loadedSceneAssets roomId model)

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
                                            -- (Zak-first, same fallback shape Actor.runScript uses)
                                            ( exitChanges, zakState1 ) =
                                                Scene.runExit oldRoom actorId model.zakState

                                            ( enterChanges, zakState2 ) =
                                                Scene.runEnter room actorId (Actor.stampCurrentScene room zakState1)

                                            nextChanges =
                                                List.concat [ rest, exitChanges, [ StartFx Fx.blindsUp ], enterChanges ]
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
                                        { model | pendingChanges = [ ScriptError ("Cannot find room " ++ roomId ++ " to change to") ] }

                            Nothing ->
                                -- Stop consuming changes and just show an error
                                { model | pendingChanges = [ ScriptError ("Door " ++ door.id ++ " is not in room") ] }

                    ActorPlayAnimation actorId animationName loop ->
                        let
                            newActors =
                                Engine.updateActor actorId (Actor.setPlayingAnimation animationName loop model.lastFrameTime) model.actors
                        in
                        -- Fire-and-continue, same as ActorSay/ActorWalkTo --
                        -- Actor.play_animation/loop_animation have no
                        -- blocking argument at the Zak level at all.
                        applyChangesHelp dt rest { model | actors = newActors }

                    CreateActor id value ->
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
                                Dict.insert id (Actor.make id id |> Actor.setZakBehavior value) model.actors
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
                        -- Zak level either. Fetching `name`'s own costume
                        -- assets, if this is the first time anything's
                        -- referenced it, is `requestCostumeAssets`'s job
                        -- (called every frame, see AnimationFrame), not
                        -- this case's -- `applyChangesHelp` itself has no
                        -- `Cmd` to return.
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

                    ScriptError _ ->
                        applyChangesHelp dt rest model

                    SilenceAllActors ->
                        applyChangesHelp dt
                            rest
                            { model | actors = Dict.map (\_ -> Actor.silence) model.actors }

                    StartFx fx ->
                        let
                            newModel =
                                model
                                    |> setFx fx
                                    |> Engine.lock
                        in
                        applyChangesHelp dt rest newModel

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
                [ H.div [ A.class "loading" ] [ H.text loading.message ]
                ]

        Booting _ ->
            H.main_ []
                [ H.div [ A.class "loading" ] [ H.text "Loading artwork..." ]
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


{-| Resolves an actor's own costume assets for this frame, regardless of
which of the two real sources applies: a separately-fetched, Zak-named
costume (`Actor.costumeName` resolving `default_costume`/`Actor.
set_costume`'s own runtime override -- the existing `loadedCostumeAssets`
lookup, unchanged), or -- once that comes up empty -- this actor's own
room-embedded `ObjectEntry.animations`, found by id in the current room's
already-loaded `sceneAssets.scene.objects` and reusing that same room's
already-loaded `spriteSheet`/`texture` (no new fetch: an object's own
animations were already decoded as part of its scene's JSON). `Nothing`
for a plain hotspot/spot marker (no costume, no matching object with
animations either) -- same as today, just now covering both sources
generically. See `design/Engine Implementation.md`'s "Costume" section.
-}
resolveCostumeAssets : PlayingModel -> SceneAssets -> Actor -> Maybe Actor.CostumeAssets
resolveCostumeAssets model sceneAssets actor =
    case Actor.costumeName model.zakState actor |> Maybe.andThen (\name -> loadedCostumeAssets name model) of
        Just costumeAssets ->
            Just costumeAssets

        Nothing ->
            sceneAssets.scene.objects
                |> List.filter (\object -> object.name == actor.id)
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


{-| An actor's own entities for this frame -- resolves its `CostumeAssets`
(`resolveCostumeAssets`, covering both a fetched costume and a room's own
object animations) then delegates the actual entity-building to
`Engine.Actor.toEntity`, the same "resolve which assets apply here,
build entities in `Engine.*`" split `Engine.Scene`'s own `frameEntity`/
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
here anymore) and this actor's own anchor Y (`Actor.absAnchor size actor`,
the "where this actor is actually standing" point `walkTo`/`isCloseTo`/
`ChangeRoom` already use -- not raw `actor.position`, which differs from
the anchor by a real, non-trivial amount for the default bottom-center
anchor ratio).
Computed uniformly for every actor, objects included -- cheap, pure
arithmetic over 1-2 short strings, consistent with this codebase's
existing "recompute per frame, don't cache" convention -- `Engine.Actor.
toEntity`'s own internal branch is what actually decides whether it's
used (only a real costumed actor's rig, never a static object).

-}
actorEntities : Mat4 -> Vec2 -> PlayingModel -> SceneAssets -> Actor -> List ( Int, WebGL.Entity )
actorEntities projectionMatrix camera model sceneAssets actor =
    case resolveCostumeAssets model sceneAssets actor of
        Just costumeAssets ->
            let
                size =
                    actorSize model actor

                scale =
                    Scene.scaleAt (Scene.parseScaling sceneAssets.scene.scaling) (Actor.absAnchor size actor).y
            in
            Actor.toEntity projectionMatrix camera sceneAssets.scene.ambientLight model.lastFrameTime costumeAssets scale actor

        Nothing ->
            []


sceneView : PlayingModel -> Html Msg
sceneView model =
    let
        room =
            Zipper.current model.rooms

        -- A room whose real `Scene`/`SpriteSheet`/`Texture` have all
        -- loaded renders via one fully z-sorted WebGL canvas (`Engine
        -- .Scene.entitiesWithZOrder`, combined with Delores's own entity
        -- and `Fx`'s own entities). Every other room (no matching
        -- `Scene` at all, or still loading/failed -- see
        -- `requestSceneAssets`) draws nothing here -- no room in
        -- `World.rooms` is ever scene-less today (`TestRoom`/`TestRoom2`,
        -- the last ones that were, have been removed), so this is a
        -- brief loading-window gap, not a real fallback path.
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

                        -- One combined, fully z-sorted list -- the scene's
                        -- own layer entities, every actor's own entities in
                        -- this room (costumed characters *and* objects
                        -- alike, both routed through `actorEntities`/
                        -- `Engine.Actor.toEntity` -- see that function's
                        -- own doc), and `Fx`'s own full-screen overlay
                        -- entities (always drawn last, see `Fx.fxZOrder`),
                        -- sorted together by the shared numeric sort key
                        -- all three carry.
                        entities =
                            (Scene.entitiesWithZOrder projectionMatrix cameraOffset assets.texture assets.spriteSheet assets.scene
                                ++ List.concatMap (actorEntities projectionMatrix cameraOffset model assets) (Engine.actorsInRoom (Just room.name) model.actors)
                                ++ Fx.entitiesWithZOrder projectionMatrix width height model.fx
                            )
                                |> List.sortBy Tuple.first
                                |> List.map Tuple.second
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
        Engine.actorsInRoom (Just room.name) model.actors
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
            [ H.text actor.id ]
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
                Engine.actorsInRoom (Just room.name) model.actors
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
                Engine.actorsInRoom (Just room.name) model.actors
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

        Booting _ ->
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
