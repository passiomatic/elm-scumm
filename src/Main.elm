port module Main exposing (main)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Audio exposing (Audio)
import Browser
import Browser.Events as E
import Color exposing (Color)
import Dict exposing (Dict)
import Duration
import Engine exposing (ActorId, SceneId, WorldChange(..))
import Engine.Actor as Actor exposing (Actor)
import Engine.Animation as Animation exposing (Costume)
import Engine.Assets as Assets exposing (LoadStatus)
import Engine.Boot as Boot
import Engine.Direction as Direction exposing (Direction(..))
import Engine.Game exposing (Game)
import Engine.Lighting as Lighting
import Engine.Motor as Motor
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (Scene)
import Engine.Sound as Sound exposing (SoundTable)
import Engine.SpriteSheet as SpriteSheet exposing (SpriteSheet)
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Engine.Camera as Camera exposing (Camera)
import Engine.Trigger as Trigger exposing (Triggers)
import Engine.Ui.DebugOverlay as DebugOverlay
import Engine.Ui.Drag as Drag exposing (Drag)
import Engine.Ui.HoverText as HoverText exposing (HoverText)
import Engine.Ui.Inventory as Inventory
import Engine.Ui.SayLine as SayLine
import Engine.Ui.VerbMenu as VerbMenu exposing (VerbMenu)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events as Events
import Html.Events.Extra.Mouse as Mouse exposing (Button(..), Event, EventOptions)
import Http
import Json.Decode as Decode
import Json.Encode as Encode
import List.Extra as List
import List.Zipper as Zipper exposing (Zipper)
import Manifest
import Math.Matrix4 as Mat4 exposing (Mat4)
import Random
import Task
import Time exposing (Posix)
import WebGL
import WebGL.Texture as GLTexture
import Zak exposing (Effect(..), LogLevel(..), Value(..), World)


{-| Fallback pixel scaling factor, used only while a scene's `SceneAssets`
haven't loaded yet -- every other scene uses its own authored
`Scene.pixelScale` instead (`sceneScalingFor`). Replaces the old hardcoded `sceneScaling = 4`
constant, which was silently wrong for any scene whose real `pixelScale`
isn't 4 (`MainStreet.json`/`AStreet.json` are both 3).
-}
defaultSceneScaling : Float
defaultSceneScaling =
    4


{-| The current scene's own authored `pixelScale` if its `Scene` has
loaded, `defaultSceneScaling` otherwise.
-}
sceneScalingFor : Maybe SceneAssets -> Float
sceneScalingFor maybeAssets =
    maybeAssets
        |> Maybe.map (\assets -> toFloat assets.scene.pixelScale)
        |> Maybe.withDefault defaultSceneScaling


{-| The game's screen in real pixels: DeloresDev's own window, 1280x720
(16:9). Fixed, like the real game's: the WebGL canvas is always this
size, whatever the browser window's.
-}
screenWidth : Float
screenWidth =
    1280


screenHeight : Float
screenHeight =
    720


{-| The interface sounds, DeloresDev's `hover_beep` setting (on by
default, `Settings.dinky:68`): a beep when the hover text moves to a new
object, a dragged item's target included, and one when the verb pop-up
opens. They're event paths, as `Game/Sounds.zak` defines them
(`hover_object`, `open_verb_menu`): Elm plays them itself, since the hover
text and the verb pop-up are Elm's (`playInterfaceSound`).
-}
hoverSound : String
hoverSound =
    "event:/ui/hover_object"


verbMenuSound : String
verbMenuSound =
    "event:/ui/open_verb_menu"


{-| The camera window in scene-space pixels: the screen divided by the
scene's own `pixelScale`. Every scene is authored so that its full height
fits (`size.y * pixelScale` is 720); a scene wider than the camera window
pans horizontally (`Camera`), a narrower one just fits.
-}
cameraSize : Float -> ( Float, Float )
cameraSize scaling =
    ( screenWidth / scaling, screenHeight / scaling )


type alias PlayingModel =
    { -- The text following the mouse over an object, while there is one.
      hoverText : Maybe HoverText

    -- The current actor's inventory row, laid out on screen -- re-read
    -- from Zak every frame (`refreshInventory`).
    , inventory : List Inventory.Slot

    -- The right-click verb pop-up, while it's open (`openVerbMenu`).
    , verbMenu : Maybe VerbMenu

    -- A left press on an inventory item, and the drag it may become
    -- (`Engine.Ui.Drag`).
    , drag : Drag Inventory.Slot
    , pendingChanges : List WorldChange

    -- Console lines waiting for `withConsoleLogs`, oldest first: a
    -- script's own `Debug.log*` (through `ScriptLog`) and the engine's
    -- own messages (`logMessage`).
    , consoleLogs : List ( LogLevel, String )

    -- Whether `Engine.Ui.DebugOverlay` is drawn over the scene; the `d`
    -- key toggles it (`debugToggleKey`).
    , showDebugOverlay : Bool

    -- The scripts' world, which carries the game they act on: the
    -- actors, the scenes, the camera, the sounds playing (`Engine.Game`,
    -- read with `game`, changed with `updateGame`).
    , world : World Game

    -- The sound table and the MP3s loaded so far: the small ones from
    -- boot, the big ones as they're first played (`withSoundLoads`).
    , soundAssets : SoundAssets

    -- Rendering assets for every scene/costume in `Manifest`, all loaded
    -- upfront (see `LoadingModel`) before `Playing` is ever reached. The
    -- scenes themselves are the game's (`Engine.Game`). `costumes` is keyed by
    -- costume name (e.g. `"DeloresAnimation"`), but
    -- `spriteSheets`/`glTextures` are keyed by *sheet name*
    -- (`Scene.sheet` / `Costume.sheet`)
    -- and shared between the two: a `SpriteSheet`/`Texture` is
    -- identified by its own sheet, not by whichever scene or costume
    -- happens to reference it, and real sheet names never collide across
    -- the two uses (no scene named `"Delores"`, no costume sheet named
    -- `"Diner"`). `sceneAssetsFor`/`costumeAssetsFor` join them on
    -- lookup (`Assets.map2`) instead of storing them pre-joined.
    , costumes : Dict String (LoadStatus Costume)
    , spriteSheets : Dict String (LoadStatus SpriteSheet)
    , glTextures : Dict String (LoadStatus GLTexture.Texture)

    -- Every scene's layer meshes, built once in `initPlaying` (see
    -- `Engine.Scene.layerMeshes`) -- kept here, not rebuilt in `view`,
    -- so each mesh keeps its JS identity and its GPU buffers stay cached.
    , sceneLayerMeshes : Dict String (List Scene.LayerMesh)
    }


{-| The game the scripts act on, which the world carries (`Engine.Game`).
-}
game : PlayingModel -> Game
game model =
    Zak.game model.world


{-| Changes the game the world carries.
-}
updateGame : (Game -> Game) -> PlayingModel -> PlayingModel
updateGame f model =
    { model | world = Zak.updateGame f model.world }


{-| A scene's full renderable bundle -- `Engine.Scene`'s `entitiesBehindActors`/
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


{-| `scene`'s `SceneAssets`: `Loaded` once the `SpriteSheet` and
`Texture` its `sheet` names have, `Failed` if either has. Every scene is
itself already decoded by the time the game is `Playing` (it's one of
`(game model).scenes`); only its sheet's assets are looked up.
-}
sceneAssetsFor : Scene -> PlayingModel -> LoadStatus SceneAssets
sceneAssetsFor scene model =
    Assets.map2
        (\spriteSheet texture ->
            SceneAssets scene spriteSheet texture (Dict.get scene.name model.sceneLayerMeshes |> Maybe.withDefault [])
        )
        (Dict.get scene.sheet model.spriteSheets |> Maybe.withDefault Assets.NotAsked)
        (Dict.get scene.sheet model.glTextures |> Maybe.withDefault Assets.NotAsked)


{-| `sceneAssetsFor`, collapsed to a `Maybe` -- `Just` only once `Loaded`
(a sheet still loading or failed becomes `Nothing`). What `sceneView`'s
WebGL branch actually wants: "is there a scene to render/size against
right now, yes or no."
-}
loadedSceneAssets : Scene -> PlayingModel -> Maybe SceneAssets
loadedSceneAssets scene model =
    case sceneAssetsFor scene model of
        Assets.Loaded assets ->
            Just assets

        _ ->
            Nothing


{-| Same shape as `sceneAssetsFor`, one level out: a costume names its
`sheet`, looked up in the same sheet-keyed `spriteSheets`/`glTextures`
dicts a `Scene` looks its own sheet up in, per this module's own "share
the SpriteSheet/Texture dicts" design.
-}
costumeAssetsFor : String -> PlayingModel -> LoadStatus Actor.CostumeAssets
costumeAssetsFor name model =
    case Dict.get name model.costumes |> Maybe.withDefault Assets.NotAsked of
        Assets.Loaded costume ->
            Assets.map2 (Actor.CostumeAssets costume.animations)
                (Dict.get costume.sheet model.spriteSheets |> Maybe.withDefault Assets.NotAsked)
                (Dict.get costume.sheet model.glTextures |> Maybe.withDefault Assets.NotAsked)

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


{-| Runs the Zak global `name` as a thread `owner` owns
(`Engine.startGlobalThread`), so it can wait, after stamping the live
state its scripts read: every actor's (`Actor.refreshLiveState`:
`_position`, `_is_walking`, ...) and the current scene
(`Scene.stampCurrent`, for `Scene.current()`). Used for every
engine-called `_on_*` entry point of `Game/SystemHelpers.zak`.
-}
callZak : Zak.ThreadOwner -> String -> List Value -> PlayingModel -> ( List WorldChange, World Game )
callZak owner name args model =
    model.world
        |> Actor.refreshLiveState (game model).actors
        |> Scene.stampCurrent (Zipper.current (game model).scenes)
        |> Engine.startGlobalThread owner name args


{-| The selected actor's action (`Engine.actionThreadsOwner`): what a click
starts. The game's before anyone is selected.
-}
selectedAction : PlayingModel -> Zak.ThreadOwner
selectedAction model =
    (game model).currentActorId
        |> Maybe.map Engine.actionThreadsOwner
        |> Maybe.withDefault Engine.gameThreadsOwner


{-| Stops the selected actor's current action: a new sentence, or a walk,
replaces it (DeloresDev's `_verb_tid` and `cancelSentence`). Only the
player's input does this; a script's own walk doesn't.
-}
cancelAction : PlayingModel -> PlayingModel
cancelAction model =
    case (game model).currentActorId of
        Just actorId ->
            { model | world = Zak.stopThreads (Engine.actionThreadsOwner actorId) model.world }

        Nothing ->
            model


{-| While input is off (`Engine.isInputLocked`), closes the verb pop-up
and clears the hover text, as DeloresDev's `inputOff` does with
`cancelAllInteractions()`. Every frame, so it also catches a block that
starts while the pop-up is open, from a trigger or a scene's `enter`.
-}
dropInteractionsWhileLocked : PlayingModel -> PlayingModel
dropInteractionsWhileLocked model =
    if Engine.isInputLocked model.world then
        { model | verbMenu = Nothing, hoverText = Nothing, drag = Drag.none }

    else
        model


{-| Applies `fn` to the actor with id `id` in `actors` (the model's), if
there is one.
-}
updateActor : ActorId -> (Actor -> Actor) -> Dict ActorId Actor -> Dict ActorId Actor
updateActor id fn actors =
    Dict.update id (Maybe.map fn) actors


{-| An actor's own rendered size (pixels) -- `vec2 0 0` for an actor with
no costume (or whose costume hasn't loaded yet), which makes
`Engine.Actor`'s anchor math a no-op, same as before the anchor existed.
Named around the actor, not the costume lookup that happens to resolve
it, since that's the concept every caller (`Actor.walkTo`/`placeIntoScene`/
`absAnchor`/`isCloseTo`) actually cares about.
-}
actorSize : PlayingModel -> Actor -> Vec2
actorSize model actor =
    Actor.costumeName model.world actor
        |> Maybe.andThen (\name -> loadedCostumeAssets name model)
        |> Maybe.andThen (\assets -> SpriteSheet.sourceSize assets.spriteSheet)
        |> Maybe.withDefault (Vector2.vec2 0 0)


-- Every rendering asset (`spriteSheets`/`glTextures`/
-- `costumes`, and the scenes themselves) is loaded upfront, in full, before `Playing` is
-- ever reached (see `Manifest.elm`/`LoadingModel`) -- so unlike the
-- lazy, discover-as-Zak-runs fetch cascade this used to be, nothing
-- here ever triggers a fetch mid-game any more.
-- `sceneAssetsFor`/`costumeAssetsFor` (above) are plain lookups against
-- already-`Loaded` dicts.


setFx : SceneFx -> PlayingModel -> PlayingModel
setFx fx model =
    updateGame (\g -> { g | fx = fx }) model


{-| The sound table (`Sounds/Sounds.json`, in `Manifest.soundTable`) and
the MP3s it lists, by file, as far as they've loaded. `NotAsked` for the
table means the game has none (`Manifest.soundTable` is empty): it plays
silently. Sounds never block the game: a table or file that fails to load
is logged and stays silent.
-}
type alias SoundAssets =
    { table : LoadStatus SoundTable
    , files : Dict String (LoadStatus Audio.Source)
    }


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

No save data is fetched at boot -- `Actor.objectActors` (scene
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
    , costumes : Dict String (LoadStatus Costume)
    , soundAssets : SoundAssets
    }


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

        -- At most one table; none for a game without sounds.
        ( soundTable, soundTableCmd ) =
            case Manifest.soundTable of
                ( _, path ) :: _ ->
                    ( Assets.Loading, Assets.fetchJson (assetUrl path) Sound.codec SoundTableReceived )

                [] ->
                    ( Assets.NotAsked, Cmd.none )
    in
    ( Loading
        { loaded = 0
        , sources = sources
        , scenes = scenes
        , spriteSheetData = spriteSheetData
        , textures = textures
        , costumes = costumes
        , soundAssets = { table = soundTable, files = Dict.empty }
        }
    , Cmd.batch
        [ sourcesCmd
        , scenesCmd
        , spriteSheetDataCmd
        , texturesCmd
        , costumesCmd
        , soundTableCmd
        ]
    )


{-| Every loaded scene, after `Scene.void`, the current one: the game
starts in no scene, and the boot scripts enter the first real one
(`Scene.enter_from`). `Bank` (a real asset with no matching
`.zak`/`define_scene`) rides along harmlessly -- it just never gets Zak
behavior attached.
-}
buildScenes : Dict String Scene -> Zipper Scene
buildScenes scenes =
    Zipper.fromCons Scene.void (Dict.values scenes)


initPlaying : Dict String Scene -> Dict String SpriteSheet -> Dict String GLTexture.Texture -> Dict String Costume -> Dict String String -> PlayingModel
initPlaying scenes spriteSheetData textures costumes sourceTexts =
    let
        -- A placeholder camera only: the first `SceneEnterFrom` (from the
        -- boot scripts, applied in `startPlaying`) builds the real one.
        ( width, height ) =
            cameraSize defaultSceneScaling

        initialGame =
            { actors = Dict.empty
            , scenes = buildScenes scenes
            , currentActorId = Nothing
            , camera = Camera.init width height width height
            , triggers = Trigger.none
            , fx = SceneFx.none

            -- Seeded for real in `startPlaying`.
            , sounds = Sound.init (Random.initialSeed 0)
            , gameTime = 0

            -- Replaced by the boot's real time in `startPlaying`.
            , lastFrameTime = Time.millisToPosix 0
            }

        world =
            Zak.init initialGame (Natives.natives ++ Actor.natives ++ Scene.natives ++ Sound.natives ++ Boot.natives sourceTexts)
                |> Zak.setThreadOwner Engine.gameThreadsOwner
    in
    { hoverText = Nothing
    , inventory = []
    , verbMenu = Nothing
    , drag = Drag.none
    , pendingChanges = []
    , consoleLogs = []
    , showDebugOverlay = False
    , world = world
    , soundAssets = { table = Assets.NotAsked, files = Dict.empty }

    -- Every scene/costume, not just the starting one, is already `Loaded`
    -- here -- `loading`'s own five dicts are the entirety of `Manifest`,
    -- so there's nothing left to fetch lazily once `Playing` starts. Kept
    -- as `LoadStatus`-wrapped dicts (rather than bare `Scene`/etc dicts)
    -- purely so `sceneAssetsFor`/`costumeAssetsFor`'s existing `Dict.get`
    -- + `Assets.map2` lookups don't need their own shape.
    , spriteSheets = Dict.map (\_ spriteSheet -> Assets.Loaded spriteSheet) spriteSheetData
    , costumes = Dict.map (\_ costume -> Assets.Loaded costume) costumes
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
      -- With the browser's click count (`MouseEvent.detail`): 2 on a
      -- double-click's second press.
    | MousePressed Event Int
    | MouseReleased Event
    | MouseRightClicked Event
    | MouseMoved Event
    | MouseLeft
    | SourceReceived String (Result Http.Error String)
    | SceneReceived String (Result Http.Error Scene)
    | SpriteSheetDataReceived String (Result Http.Error SpriteSheet)
    | TextureReceived String (Result GLTexture.Error GLTexture.Texture)
    | CostumeReceived String (Result Http.Error Costume)
    | SoundTableReceived (Result Http.Error SoundTable)
    | SoundReceived String (Result Audio.LoadError Audio.Source)
    | ReadyToPlay Posix
    | DebugOverlayToggled


{-| Every console line goes out as *one* ordered list per call, not
one call per entry: `Cmd.batch` doesn't promise same-order dispatch for
independently-mapped port calls, and in a real browser one-call-per-entry
came back in reverse order. `game.html` subscribes and iterates the list
in order, calling `console[entry.level](entry.message)`.
-}
port logToConsole : List { level : String, message : String } -> Cmd msg


{-| `elm-audio`'s two ports (the names are fixed by the package), served
by `Misc/elm-audio.js`'s `startAudio(app)` in `game.html`.
-}
port audioPortToJS : Encode.Value -> Cmd msg


port audioPortFromJS : (Decode.Value -> msg) -> Sub msg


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


{-| The game's one log drain: after every `update`, whatever is waiting in
`consoleLogs` (a script's own `Debug.log*`, plus the engine's own
`logError`s) goes to the browser console, and the buffer is emptied.
Draining here, once, rather than next to each of the many places a line
can be added (clicks, ticks, `SceneEnterFrom`, `callGlobal`, ...), means a
new one can't forget to.
-}
withConsoleLogs : ( Model, Cmd Msg ) -> ( Model, Cmd Msg )
withConsoleLogs ( model, cmd ) =
    case model of
        Playing playing ->
            case playing.consoleLogs of
                [] ->
                    ( model, cmd )

                entries ->
                    ( Playing { playing | consoleLogs = [] }
                    , Cmd.batch [ cmd, logToConsole (List.map consoleEntry entries) ]
                    )

        _ ->
            ( model, cmd )


{-| The game's sound loads, derived from the model after every `update`
(like `withConsoleLogs`), so no branch of `update` has to ask for one:
every MP3 the model wants and hasn't asked for yet is marked `Loading`
and fetched (`Audio.loadAudio`, through `elm-audio`'s JS). Wanted are:

  - while loading, the small sounds (`Sound.smallFiles`), once the table
    is in; the boot waits for them (`soundsSettled`);
  - while playing, the files of the sounds playing: a big one loads the
    first time it's played, and joins in where it would be by then.

-}
withSoundLoads : ( Model, Cmd Msg ) -> ( Model, Cmd Msg, Audio.AudioCmd Msg )
withSoundLoads ( model, cmd ) =
    case model of
        Loading loading ->
            let
                wanted =
                    case loading.soundAssets.table of
                        Assets.Loaded table ->
                            Sound.smallFiles table

                        _ ->
                            []

                ( sounds, audioCmd ) =
                    requestSounds wanted loading.soundAssets
            in
            ( Loading { loading | soundAssets = sounds }, cmd, audioCmd )

        Playing playing ->
            let
                ( sounds, audioCmd ) =
                    requestSounds (Sound.files (game playing).sounds) playing.soundAssets
            in
            ( Playing { playing | soundAssets = sounds }, cmd, audioCmd )

        BootFailed _ ->
            ( model, cmd, Audio.cmdNone )


requestSounds : List String -> SoundAssets -> ( SoundAssets, Audio.AudioCmd Msg )
requestSounds wanted sounds =
    let
        new =
            wanted
                |> List.filter (\file -> not (Dict.member file sounds.files))
                |> List.unique
    in
    ( { sounds | files = List.foldl (\file -> Dict.insert file Assets.Loading) sounds.files new }
    , new
        |> List.map (\file -> Audio.loadAudio (SoundReceived file) (soundUrl file))
        |> Audio.cmdBatch
    )


{-| A table file's URL: the converter writes the MP3s next to the table,
in `Sounds/`.
-}
soundUrl : String -> String
soundUrl file =
    Manifest.baseFolder ++ "/Sounds/" ++ file


{-| One line as the record `logToConsole` sends: `game.html` calls
`console[entry.level](entry.message)`.
-}
consoleEntry : ( LogLevel, String ) -> { level : String, message : String }
consoleEntry ( level, message ) =
    { level = consoleMethod level, message = message }


{-| The browser `console` method for each `LogLevel`. Only `LogWarning`
differs from its Zak name: `console.warn`, not `console.warning`.
-}
consoleMethod : LogLevel -> String
consoleMethod level =
    case level of
        LogPrint ->
            "log"

        LogDebug ->
            "debug"

        LogInfo ->
            "info"

        LogWarning ->
            "warn"

        LogError ->
            "error"


{-| Adds a line to `consoleLogs`, the same buffer a script's own
`Debug.log*` lines reach through `ScriptLog`, so it reaches the console
through `withConsoleLogs`, in order with the script's own output.
-}
logMessage : LogLevel -> String -> PlayingModel -> PlayingModel
logMessage level message model =
    { model | consoleLogs = model.consoleLogs ++ [ ( level, message ) ] }


logError : String -> PlayingModel -> PlayingModel
logError =
    logMessage LogError


{-| Sets `hoverText` -- the text under the mouse ("Look at hot dog",
"Enter Diner"), drawn at `position` (screen pixels) -- by asking Zak:
`Game/SystemHelpers.zak`'s `_create_hover_name(object)`, a port of real
DeloresDev's own function of that name, for the hovered object's Zak
table (a scene object's or an inventory item's alike). A string answer is
shown; `nil` (no `name`, or no such default verb) shows nothing, as does
nothing hovered at all.

Asked again on every mouse move, where DeloresDev builds the text once on
entering an object and only moves it after: same text, simpler state.

Read-only by construction: the `World` the call returns is dropped, apart
from the `Log`s it queued (`keepLogs`), so a `Debug.log` inside hover
code still reaches the console. An error is logged on *every* mouse move, deliberately not
deduplicated -- a broken `_create_hover_name` is a bug to fix, not a
state to live with quietly.
-}
createHoverText : Maybe Value -> Vec2 -> PlayingModel -> PlayingModel
createHoverText hovered position model =
    case hovered of
        Nothing ->
            { model | hoverText = Nothing }

        Just table ->
            case Engine.queryGlobal "_create_hover_name" [ table ] model.world of
                Ok ( value, state ) ->
                    { model
                        | hoverText =
                            case value of
                                String text ->
                                    Just { text = text, position = position, target = hoverTarget model.world table text }

                                _ ->
                                    Nothing
                    }
                        |> keepLogs state

                Err message ->
                    logError message { model | hoverText = Nothing }


{-| DeloresDev's hover beep (`SystemHelpers.dinky:930-933`,
`UIHelpers.dinky:259`): plays `hoverSound` when the hover text, `before`
this mouse move, now shows for another object (`HoverText.target`), or
for one again after the mouse left it. Hovering and dragging an item
alike.
-}
beepOnNewHover : PlayingModel -> PlayingModel -> PlayingModel
beepOnNewHover before after =
    case after.hoverText of
        Just { target } ->
            if Maybe.map .target before.hoverText /= Just target then
                playInterfaceSound hoverSound after

            else
                after

        Nothing ->
            after


{-| Plays an interface sound (`hoverSound`, `verbMenuSound`) between two
frames, at the last frame's time: `elm-audio`'s 50 ms offset still puts
that in the future (`Sound.audioOffsetMs`), so it plays whole. Its handle
comes from the scripts' own counter (`Sound.nextHandle`). Not queued as
a change, as that would hold back the click that often follows a mouse
move.
-}
playInterfaceSound : String -> PlayingModel -> PlayingModel
playInterfaceSound event model =
    let
        ( handle, world ) =
            Sound.nextHandle model.world
    in
    playSound (game model).lastFrameTime { handle = handle, event = event, global = False, attachedTo = Nothing } { model | world = world }


{-| A string unique to a hovered object, keying its hover text: its engine
id, or for an inventory item (which has none) its key, else the text.
-}
hoverTarget : World Game -> Value -> String -> String
hoverTarget state table text =
    case ( Zak.getField "_id" table state, Zak.getField "_key" table state ) of
        ( Just (Number id), _ ) ->
            String.fromFloat id

        ( _, Just (String key) ) ->
            key

        _ ->
            text


{-| Keeps only the `Debug.log*` output of a read-only Zak query (hover
text, the inventory view, the verb menu): `state` began as
`model.world`, so its queue is the model's own followed by whatever
the query added. Only those new `Log`s reach `consoleLogs`; the query's
other effects are dropped along with its `World`.
-}
keepLogs : World Game -> PlayingModel -> PlayingModel
keepLogs state model =
    let
        ( before, _ ) =
            Zak.takeEffects model.world

        ( after, _ ) =
            Zak.takeEffects state

        logs =
            List.filterMap
                (\effect ->
                    case effect of
                        Log level message ->
                            Just ( level, message )

                        Effect _ _ ->
                            Nothing
                )
                (List.drop (List.length before) after)
    in
    { model | consoleLogs = model.consoleLogs ++ logs }


{-| A mouse event's position in screen pixels -- the scene wrapper's own
physical pixels, the space the inventory row (`Engine.Ui.Inventory`) lives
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
drawn on top of the scene), else a scene object/actor. A JSON-only scene
object (no `define_object`, e.g. Diner's counter) has no table -- in
DeloresDev terms it has no `name` -- so it counts as nothing hovered.
-}
hoveredTable : Event -> PlayingModel -> Maybe Value
hoveredTable event model =
    case Inventory.hitTest (screenPoint event) model.inventory of
        Just slot ->
            Just slot.item

        Nothing ->
            sceneTableAt event model


{-| The Zak table of the scene object or actor under the mouse, if it has
one (`hoveredTable`).
-}
sceneTableAt : Event -> PlayingModel -> Maybe Value
sceneTableAt event model =
    let
        scene =
            Zipper.current (game model).scenes

        scenePoint =
            toScenePoint event.offsetPos (sceneScalingFor (loadedSceneAssets scene model)) (game model).camera
    in
    Actor.findAt (game model).currentActorId scenePoint (Actor.actorsInScene (Just scene.id) (game model).actors)
        |> Maybe.andThen .zakBehavior


{-| What the dragged item would be dropped on: another item under the
mouse, else a scene object or actor, as DeloresDev's `dragInventory`
looks (`findButtonAt`, then `findActorObjectAt`). The item itself, still
in its slot, doesn't count.
-}
dropTarget : Inventory.Slot -> Event -> PlayingModel -> Maybe Value
dropTarget dragged event model =
    case Inventory.hitTest (screenPoint event) model.inventory of
        Just slot ->
            if slot.item /= dragged.item then
                Just slot.item

            else
                sceneTableAt event model

        Nothing ->
            sceneTableAt event model


{-| The label of the sentence dropping `item` on `target` would run
(`Game/SystemHelpers.zak`'s `_drag_sentence`), or `Nothing` when they make
none. Read-only, like the hover text: only the logs it queued are kept.
The sentence is a table the query made, so its label is read from the
query's own world, before that's dropped.
-}
dragLabel : Value -> Value -> PlayingModel -> ( Maybe String, PlayingModel )
dragLabel item target model =
    case Engine.queryGlobal "_drag_sentence" [ item, target ] model.world of
        Ok ( sentence, state ) ->
            ( case Zak.getField "label" sentence state of
                Just (String label) ->
                    Just label

                _ ->
                    Nothing
            , keepLogs state model
            )

        Err message ->
            ( Nothing, logError message model )


{-| The hover text while `item` is dragged over `target`: the label of the
sentence a drop would run ("Take photo of Dave"), or none. Asked again on
every mouse move, with nothing remembered between two moves, unlike
DeloresDev's `last_drag_obj`, which can leave a stale target.
-}
dragHoverText : Value -> Maybe Value -> Vec2 -> PlayingModel -> PlayingModel
dragHoverText item target position model =
    case target of
        Nothing ->
            { model | hoverText = Nothing }

        Just table ->
            let
                ( label, queried ) =
                    dragLabel item table model
            in
            { queried | hoverText = label |> Maybe.map (\text -> { text = text, position = position, target = hoverTarget model.world table text }) }


{-| Drops `item` on `target`: a new sentence, run by `_on_item_dropped`,
when the two make one; otherwise nothing, and the current action carries
on. Not while the last click's changes are still pending, like a click.
-}
dropItem : Value -> Maybe Value -> PlayingModel -> PlayingModel
dropItem item target model =
    case target of
        Just table ->
            let
                ( label, queried ) =
                    dragLabel item table model
            in
            if label /= Nothing && List.isEmpty queried.pendingChanges then
                let
                    dropped =
                        cancelAction queried

                    ( changes, newWorld ) =
                        callZak (selectedAction dropped) "_on_item_dropped" [ item, table ] dropped
                in
                { dropped | pendingChanges = changes, world = newWorld }

            else
                queried

        Nothing ->
            model


{-| A left click on `table`, a scene object or an inventory item: a new
sentence, its default verb (`_on_object_clicked`).
-}
leftClick : Value -> PlayingModel -> PlayingModel
leftClick table model =
    let
        clicked =
            cancelAction model

        ( changes, newWorld ) =
            callZak (selectedAction clicked) "_on_object_clicked" [ table ] clicked
    in
    { clicked | pendingChanges = changes, world = newWorld }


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


{-| The selected actor's Zak table, once `Actor.select` has run.
-}
currentActorValue : PlayingModel -> Maybe Value
currentActorValue model =
    (game model).currentActorId
        |> Maybe.andThen (\id -> Actor.get id (game model).actors)
        |> Maybe.andThen .zakBehavior


{-| Re-reads what the current actor carries -- the game's
`Inventory.view(actor)` (`Game/InventoryHelpers.zak`), asked once per
frame (read-only, like hover text) -- and lays it out on screen
(`Engine.Ui.Inventory.layout`). Asking every frame, instead of
DeloresDev's own hand-called `refreshInventory()`, means a pickup, a
removal or an item's icon changing can't leave the row stale. A game
without an `Inventory` global has no row, and no error; any other
failure is logged every frame, deliberately (see `createHoverText`).
-}
refreshInventory : PlayingModel -> PlayingModel
refreshInventory model =
    case ( inventoryAssets model, currentActorValue model ) of
        ( Just ( sheet, _ ), Just actorValue ) ->
            case Engine.queryField "Inventory" "view" [ actorValue ] model.world of
                Just (Ok ( value, state )) ->
                    let
                        entry itemView =
                            case ( Zak.getField "item" itemView state, Zak.getField "icon" itemView state ) of
                                ( Just item, Just (String icon) ) ->
                                    Just { item = item, icon = icon }

                                _ ->
                                    Nothing

                        entries =
                            Zak.items value state
                                |> Maybe.withDefault []
                                |> List.filterMap entry
                    in
                    { model | inventory = Inventory.layout screenWidth screenHeight sheet entries }
                        |> keepLogs state

                Just (Err message) ->
                    logError message { model | inventory = [] }

                Nothing ->
                    { model | inventory = [] }

        -- Nothing to show yet: the sheet hasn't loaded, or nobody is
        -- selected (`Actor.select`), so there's no actor to ask about.
        _ ->
            { model | inventory = [] }


{-| A thread's own error (from `Zak.tick`). No source line snippet: a
thread error carries no file identity to look one up with.
-}
threadErrorMessage : Zak.Error -> String
threadErrorMessage error =
    "Zak thread error: " ++ Zak.errorToString "" error


loadingUpdate : Msg -> LoadingModel -> ( Model, Cmd Msg )
loadingUpdate msg loading =
    case msg of
        SourceReceived key (Ok text) ->
            tryStartPlaying Nothing { loading | loaded = loading.loaded + 1, sources = Dict.insert key (Assets.Loaded text) loading.sources }

        SourceReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading " ++ key), Cmd.none )

        SceneReceived key (Ok scene) ->
            tryStartPlaying Nothing { loading | loaded = loading.loaded + 1, scenes = Dict.insert key (Assets.Loaded scene) loading.scenes }

        SceneReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading scene " ++ key), Cmd.none )

        SpriteSheetDataReceived key (Ok spriteSheet) ->
            tryStartPlaying Nothing { loading | loaded = loading.loaded + 1, spriteSheetData = Dict.insert key (Assets.Loaded spriteSheet) loading.spriteSheetData }

        SpriteSheetDataReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading sprite sheet " ++ key), Cmd.none )

        TextureReceived key (Ok texture) ->
            tryStartPlaying Nothing { loading | loaded = loading.loaded + 1, textures = Dict.insert key (Assets.Loaded texture) loading.textures }

        TextureReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading atlas texture for " ++ key), Cmd.none )

        CostumeReceived key (Ok costume) ->
            tryStartPlaying Nothing { loading | loaded = loading.loaded + 1, costumes = Dict.insert key (Assets.Loaded costume) loading.costumes }

        CostumeReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading costume " ++ key), Cmd.none )

        -- Sounds never fail the boot: a failure is logged and stays
        -- silent (`SoundAssets`).
        SoundTableReceived result ->
            let
                ( sounds, warning ) =
                    receiveSoundTable result loading.soundAssets
            in
            tryStartPlaying Nothing { loading | loaded = loading.loaded + 1, soundAssets = sounds }
                |> withWarning warning

        SoundReceived file result ->
            let
                ( sounds, warning ) =
                    receiveSound file result loading.soundAssets
            in
            tryStartPlaying Nothing { loading | loaded = loading.loaded + 1, soundAssets = sounds }
                |> withWarning warning

        ReadyToPlay time ->
            tryStartPlaying (Just time) loading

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


{-| Records the sound table's arrival, and a warning for the console if
it failed.
-}
receiveSoundTable : Result Http.Error SoundTable -> SoundAssets -> ( SoundAssets, Maybe String )
receiveSoundTable result sounds =
    case result of
        Ok table ->
            ( { sounds | table = Assets.Loaded table }, Nothing )

        Err _ ->
            let
                message =
                    "Couldn't load the sound table: the game plays without sound"
            in
            ( { sounds | table = Assets.Failed message }, Just message )


{-| Records an MP3's arrival, and a warning for the console if it failed.
-}
receiveSound : String -> Result Audio.LoadError Audio.Source -> SoundAssets -> ( SoundAssets, Maybe String )
receiveSound file result sounds =
    case result of
        Ok source ->
            ( { sounds | files = Dict.insert file (Assets.Loaded source) sounds.files }, Nothing )

        Err error ->
            let
                message =
                    "Couldn't load sound " ++ file ++ " (" ++ audioLoadErrorToString error ++ "): it stays silent"
            in
            ( { sounds | files = Dict.insert file (Assets.Failed message) sounds.files }, Just message )


audioLoadErrorToString : Audio.LoadError -> String
audioLoadErrorToString error =
    case error of
        Audio.FailedToDecode ->
            "failed to decode"

        Audio.NetworkError ->
            "network error"

        Audio.UnknownError ->
            "unknown error"

        Audio.ErrorThatHappensWhenYouLoadMoreThan1000SoundsDueToHackyWorkAroundToMakeThisPackageBehaveMoreLikeAnEffectPackage ->
            "more than 1000 sounds loaded"


{-| Sends `warning` to the browser console, while still loading (no
`consoleLogs` to queue it in yet).
-}
withWarning : Maybe String -> ( Model, Cmd Msg ) -> ( Model, Cmd Msg )
withWarning warning ( model, cmd ) =
    case warning of
        Just message ->
            ( model, Cmd.batch [ cmd, logToConsole [ { level = consoleMethod LogWarning, message = message } ] ] )

        Nothing ->
            ( model, cmd )


{-| Whether the boot can stop waiting for sounds: every small one
(`Sound.smallFiles`) has loaded or failed. No table, or a failed one,
means no sounds to wait for. The big ones load on first play.
-}
soundsSettled : SoundAssets -> Bool
soundsSettled sounds =
    case sounds.table of
        Assets.Loaded table ->
            Sound.smallFiles table
                |> List.all
                    (\file ->
                        case Dict.get file sounds.files of
                            Just (Assets.Loaded _) ->
                                True

                            Just (Assets.Failed _) ->
                                True

                            _ ->
                                False
                    )

        Assets.Loading ->
            False

        Assets.NotAsked ->
            True

        Assets.Failed _ ->
            True


{-| Checked after every `*Received` message -- only actually starts the
game once every one of `Manifest`'s files has landed `Loaded` in all
five `loading` dicts (and the small sounds have settled); otherwise just
keeps waiting, whichever ones arrived first. Once they have, it asks for
the time (`ReadyToPlay`) and starts with it: the game's clock
(`lastFrameTime`) begins there, so a sound the boot scripts start gets a
real start time, not the epoch, and it seeds Zak's and the sounds'
random generators. Unlike the old staged `Loading -> Booting -> Playing`
flow, there's no second wait once this succeeds: every costume/texture
`ActorPlaceAtPosition` could ever need is already real by the time boot's Zak
`main()` runs, so `startPlaying` applies its `changes` immediately.
-}
tryStartPlaying : Maybe Posix -> LoadingModel -> ( Model, Cmd Msg )
tryStartPlaying startTime loading =
    case firstFailure loading of
        Just message ->
            ( BootFailed message, Cmd.none )

        Nothing ->
            case ( Assets.allLoadedDict loading.sources, Assets.allLoadedDict loading.scenes, Assets.allLoadedDict loading.spriteSheetData ) of
                ( Just sourceTexts, Just scenes, Just spriteSheetData ) ->
                    case ( Assets.allLoadedDict loading.textures, Assets.allLoadedDict loading.costumes, soundsSettled loading.soundAssets ) of
                        ( Just textures, Just costumes, True ) ->
                            case startTime of
                                Just time ->
                                    startPlaying time loading sourceTexts scenes spriteSheetData textures costumes

                                Nothing ->
                                    ( Loading loading, Task.perform ReadyToPlay Time.now )

                        _ ->
                            ( Loading loading, Cmd.none )

                _ ->
                    ( Loading loading, Cmd.none )


{-| Runs Zak's boot chain and applies its resulting `changes` -- the
whole reason this can happen in one step, unlike the old
`tryStartPlaying`/`finishBooting` split, is that every costume/texture
`ActorPlaceAtPosition`'s anchor math could need is already `Loaded` in `scenes`/
`spriteSheetData`/`textures`/`costumes` by the time this runs: nothing
is ever placed against a costume size of `vec2 0 0` and corrected later.
-}
startPlaying : Posix -> LoadingModel -> Dict String String -> Dict String Scene -> Dict String SpriteSheet -> Dict String GLTexture.Texture -> Dict String Costume -> ( Model, Cmd Msg )
startPlaying time loading sourceTexts loadedScenes spriteSheetData textures costumes =
    let
        -- Scenes get their engine ids here: from `Engine.firstSceneId`, in
        -- name order (their own namespace, apart from actors).
        scenes =
            loadedScenes
                |> Dict.toList
                |> List.indexedMap (\index ( name, scene ) -> ( name, { scene | id = Engine.firstSceneId + index } ))
                |> Dict.fromList

        -- Every loaded scene's own geometry becomes real,
        -- clickable object-actors. `SceneEnterFrom`'s own handler only
        -- ever updates the *arriving* actor's record, it never
        -- creates a destination scene's object-actors, so this is
        -- the one place that has to happen for any of them. Each
        -- object gets its own id, from `Engine.firstObjectId` on,
        -- so names repeated across scenes (`star1`, `streetLight1`)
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
            initPlaying scenes spriteSheetData textures costumes sourceTexts
                |> (\model ->
                        { model
                            | soundAssets = loading.soundAssets
                            , world =
                                reseedWorld (Time.posixToMillis time) model.world
                                    |> Boot.seedScenes (game model).scenes allObjectActors
                                    |> (case loading.soundAssets.table of
                                            Assets.Loaded table ->
                                                Sound.seedEvents table

                                            _ ->
                                                identity
                                       )
                                    |> Zak.updateGame
                                        (\g ->
                                            { g
                                                | actors = allObjectActors
                                                , sounds = Sound.init (Random.initialSeed (Time.posixToMillis time))
                                                , lastFrameTime = time
                                            }
                                        )
                        }
                   )

        ( bootedModel, changes ) =
            case Boot.attachBehaviors sourceTexts modelWithActors.world (game modelWithActors).actors (game modelWithActors).scenes of
                Ok result ->
                    ( { modelWithActors | world = Zak.updateGame (\g -> { g | actors = result.actors, scenes = result.scenes }) result.state }, result.changes )

                Err error ->
                    -- As if Engine.Boot's sources had defined nothing -- every
                    -- actor/scene just keeps using `Actor.elmDispatch`'s generic
                    -- fallback replies, same as before this module existed.
                    -- Logged, not silent: a broken .zak file used to fail with
                    -- zero diagnostic signal anywhere. `Zak.errorToString`
                    -- needs the failing source's own text for its line snippet --
                    -- `Boot.bootFile` is the one file `attachBehaviors` actually
                    -- runs directly, so that's the text looked up here. A
                    -- error that actually originated inside a file
                    -- `Boot.zak` merely included still renders against
                    -- `Boot.zak`'s own text, so the row/col and message are
                    -- always right but the printed source line may not be --
                    -- a `Zak.Error`'s position carries no file identity to
                    -- fix that with.
                    let
                        message =
                            case error of
                                Boot.ScriptError scriptError ->
                                    Zak.errorToString
                                        (Dict.get Boot.bootFile sourceTexts |> Maybe.withDefault "")
                                        scriptError

                                Boot.BootFileNotFound ->
                                    "Boot error: " ++ Boot.bootFile ++ " was not found among the loaded Zak sources"
                    in
                    ( logError ("Zak boot error (a .zak source failed to parse/run; continuing as if it defined nothing): " ++ message) modelWithActors
                    , []
                    )

        -- `dt = 0` is fine here -- nothing boot-time produces depends on
        -- elapsed time (no animation timing).
        afterBoot =
            applyChangesHelp 0 changes bootedModel

        -- Placing the starting actor into the starting scene is now
        -- real content too -- `Boot.zak`'s own `main()` ends with a
        -- real `Scene.enter_from(Diner.MainStreetDoor)` call, which
        -- queues its own `SceneEnterFrom` effect exactly like any other
        -- door transition, already applied above as part of
        -- `changes`/`afterBoot`. Nothing left to synthesize here --
        -- `afterBoot` already reflects it. Only the "did boot even
        -- select someone" warning survives, unrelated to placement
        -- itself: a broken boot script can still skip `Actor.select`
        -- (in which case `Scene.enter_from`'s own effect would have
        -- failed loudly too, via `UndefinedName "_current_actor"" --
        -- this is a defense-in-depth check, not the only signal).
        newModel =
            case (game afterBoot).currentActorId of
                Just _ ->
                    afterBoot

                Nothing ->
                    logMessage LogWarning "Zak boot warning: main() never called Actor.select -- no actor is placed in the starting scene" afterBoot
    in
    -- Boot has to enter a scene: the scripts alone decide where the game
    -- starts. What it logged (a script error, say) still reaches the
    -- console.
    if Scene.isVoid (Zipper.current (game newModel).scenes) then
        ( BootFailed "Oops! Boot.zak's main() never entered a scene (Scene.enter_from). See the console."
        , logToConsole (List.map consoleEntry newModel.consoleLogs)
        )

    else
        ( Playing newModel, Cmd.none )


{-| `Zak.init` (called once, inside `initPlaying`) is pure, so a new
world's random seed always starts from the same fixed default -- harmless
for loading itself (nothing in this game's boot-time `enter`/`exit`
hooks calls a `Random.*` native), but real entropy for actual gameplay
has to come from somewhere the interpreter itself can't reach. `millis`
is the boot's own time (`ReadyToPlay`), the same one the game's clock
starts from, so real entropy is in place before any script runs.
-}
reseedWorld : Int -> World Game -> World Game
reseedWorld millis world =
    Zak.reseed millis world


playingUpdate : Msg -> PlayingModel -> ( PlayingModel, Cmd Msg )
playingUpdate msg model =
    case msg of
        AnimationFrame time ->
            let
                -- Turn into seconds, clamped to a sane maximum: a
                -- backgrounded tab resuming later would otherwise compute
                -- one huge dt (discovered live, back when `lastFrameTime`
                -- started at the Unix epoch, before `startPlaying` gave it
                -- the boot's real time: it froze the "blinds_up" fx fully
                -- "closed" forever, since its own 0.4s duration is
                -- instantly blown through in one huge step -- see
                -- SceneFx.update -- and sent every dt-driven actor update
                -- just as far out).
                dt =
                    min (1 / 15) (toFloat (Time.posixToMillis time - Time.posixToMillis (game model).lastFrameTime) / 1000)

                scene =
                    Zipper.current (game model).scenes

                actors =
                    Actor.actorsInScene (Just scene.id) (game model).actors

                newModel =
                    List.foldl
                        (\a accum ->
                            let
                                ( arrived, updatedActor ) =
                                    Motor.update dt a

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
                                    case Actor.costumeName accum.world updatedActor of
                                        Just _ ->
                                            let
                                                size =
                                                    actorSize model updatedActor

                                                y =
                                                    (Actor.absAnchor size updatedActor).y
                                            in
                                            { updatedActor | zOrder = Actor.actorZOrder scene.size.y y, costumeSize = Just size }

                                        Nothing ->
                                            updatedActor

                                accumWithActor =
                                    updateGame (\g -> { g | actors = Dict.insert a.id newActor g.actors }) accum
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
                                        ( changes, newWorld ) =
                                            callZak (Engine.actionThreadsOwner a.id) "_on_actor_arrived" [ targetValue ] accumWithActor
                                    in
                                    { accumWithActor | world = newWorld, pendingChanges = accumWithActor.pendingChanges ++ changes }

                                _ ->
                                    accumWithActor
                        )
                        (updateGame (\g -> { g | gameTime = g.gameTime + dt }) model)
                        actors
                        |> updateGame (SceneFx.update dt)
                        |> applyChanges dt
                        |> updateTriggers
                        |> fireAnimationTriggers (game model).lastFrameTime time (game model).actors
                        |> settleAnimations time
                        |> updateGame (Camera.update dt (actorSize model))
                        |> tickZak dt
                        |> dropInteractionsWhileLocked
                        |> refreshInventory
            in
            let
                -- A sound that ended (or was stopped) this frame reads as
                -- stopped to scripts from the next (`Sound.is_playing`).
                sounds =
                    Sound.prune time (game newModel).sounds
            in
            ( { newModel
                | world =
                    Sound.syncPlaying sounds (queuedSoundHandles newModel.pendingChanges) newModel.world
                        |> Zak.updateGame (\g -> { g | lastFrameTime = time, sounds = sounds })
              }
            , Cmd.none
            )

        MouseMoved event ->
            if Engine.isInputLocked model.world then
                -- No hover text while input is off.
                ( { model | hoverText = Nothing }, Cmd.none )

            else
                let
                    moved =
                        { model | drag = Drag.move (screenPoint event) model.drag }
                in
                case ( Drag.dragged moved.drag, moved.verbMenu ) of
                    ( Just ( slot, _ ), _ ) ->
                        -- A dragged item previews what dropping it here
                        -- would do.
                        ( dragHoverText slot.item (dropTarget slot event moved) (screenPoint event) moved
                            |> beepOnNewHover model
                        , Cmd.none
                        )

                    ( Nothing, Just menu ) ->
                        -- An open pop-up highlights the row under the mouse;
                        -- the hover text stays hidden until it closes.
                        ( { moved | verbMenu = Just (VerbMenu.hover (screenPoint event) menu) }
                        , Cmd.none
                        )

                    ( Nothing, Nothing ) ->
                        -- The hover text previews what a left-click would do -- built
                        -- in Zak (`createHoverText`), for an inventory item (checked
                        -- first: the row is drawn on top) or a scene object alike --
                        -- and follows the mouse while it's over one.
                        ( createHoverText (hoveredTable event moved) (screenPoint event) moved
                            |> beepOnNewHover model
                        , Cmd.none
                        )

        MouseLeft ->
            -- Leaving the scene drops a drag on nothing.
            ( { model | hoverText = Nothing, drag = Drag.none }, Cmd.none )

        DebugOverlayToggled ->
            ( { model | showDebugOverlay = not model.showDebugOverlay }, Cmd.none )

        SoundReceived file result ->
            let
                ( sounds, warning ) =
                    receiveSound file result model.soundAssets
            in
            ( { model | soundAssets = sounds }
                |> (warning |> Maybe.map (logMessage LogWarning) |> Maybe.withDefault identity)
            , Cmd.none
            )

        MousePressed event clickCount ->
            if event.button /= MainButton || Engine.isInputLocked model.world then
                -- The right button goes through `contextmenu`
                -- (`MouseRightClicked`).
                ( model, Cmd.none )

            else
                case ( model.verbMenu, Inventory.hitTest (screenPoint event) model.inventory ) of
                    ( Nothing, Just slot ) ->
                        -- An item waits for the release: a click, or a
                        -- drag (`Engine.Ui.Drag`).
                        ( { model | drag = Drag.press slot (screenPoint event) }, Cmd.none )

                    ( Nothing, Nothing ) ->
                        if clickCount >= 2 then
                            -- A double-click's second press, in the scene:
                            -- the walk the first one started goes fast, and
                            -- nothing else happens, as in DeloresDev's
                            -- `_clickedDownAt` (`SystemHelpers.dinky:982`).
                            ( case (game model).currentActorId of
                                Just actorId ->
                                    updateGame (\g -> { g | actors = updateActor actorId (Actor.setFastWalk True) g.actors }) model

                                Nothing ->
                                    model
                            , Cmd.none
                            )

                        else
                            pressed event model

                    _ ->
                        -- Anything else acts on the press, as DeloresDev's
                        -- `_clickedDownAt`: the pop-up's rows, a scene
                        -- object, the floor.
                        pressed event model

        MouseReleased event ->
            let
                released =
                    { model | drag = Drag.none }
            in
            if event.button /= MainButton then
                ( model, Cmd.none )

            else if Engine.isInputLocked model.world then
                ( released, Cmd.none )

            else
                case Drag.release model.drag of
                    Drag.Clicked slot ->
                        -- An item pressed and let go: a left click on it.
                        if List.isEmpty released.pendingChanges then
                            ( leftClick slot.item released, Cmd.none )

                        else
                            ( released, Cmd.none )

                    Drag.Dropped slot _ ->
                        ( dropItem slot.item (dropTarget slot event released) { released | hoverText = Nothing }, Cmd.none )

                    Drag.NoRelease ->
                        ( released, Cmd.none )

        MouseRightClicked event ->
            pressed event model

        _ ->
            ( model, Cmd.none )


{-| A press that acts at once: a right click anywhere, or a left one
anywhere but on an inventory item. Any press while the verb pop-up is open
is the pop-up's, as real `_clickedDownAt` returns `HANDLED` once it has
closed it: a row runs its verb, anywhere else only closes it. Otherwise
it's an item, a scene object or the floor (`clickedOutsideMenu`).
-}
pressed : Event -> PlayingModel -> ( PlayingModel, Cmd Msg )
pressed event model =
    if Engine.isInputLocked model.world then
        -- A `Thread.with_input_off` block is running, and the player's
        -- input is off (`Engine.isInputLocked`).
        ( model, Cmd.none )

    else
        case model.verbMenu of
            Just menu ->
                let
                    closed =
                        { model | verbMenu = Nothing }
                in
                case VerbMenu.hitTest (screenPoint event) menu of
                    Just row ->
                        let
                            chosen =
                                cancelAction closed

                            ( changes, newWorld ) =
                                callZak (selectedAction chosen) "_on_verb_chosen" [ menu.target, String row.verb ] chosen
                        in
                        ( { chosen | pendingChanges = chosen.pendingChanges ++ changes, world = newWorld }
                        , Cmd.none
                        )

                    Nothing ->
                        ( closed, Cmd.none )

            Nothing ->
                clickedOutsideMenu event model


{-| A press with no verb pop-up open: a right click on an item, or either
button on a scene object or the floor. A right click on an item or an
object opens the pop-up (`openVerbMenu`), a left one hands it to
`_on_object_clicked`. A left press on an item waits for the release
instead (`MousePressed`).
-}
clickedOutsideMenu : Event -> PlayingModel -> ( PlayingModel, Cmd Msg )
clickedOutsideMenu event model =
    let
        rightClick =
            event.button == SecondButton

        scene =
            Zipper.current (game model).scenes

        scenePoint =
            toScenePoint event.offsetPos (sceneScalingFor (loadedSceneAssets scene model)) (game model).camera

        clickTable table =
            if rightClick then
                ( openVerbMenu table (screenPoint event) model, Cmd.none )

            else
                ( leftClick table model, Cmd.none )
    in
    -- Don't start another script if we still consuming
    --    changes from previous run
    if List.isEmpty model.pendingChanges then
        case Inventory.hitTest (screenPoint event) model.inventory of
            Just slot ->
                -- An inventory item: a left click's verb runs right away,
                -- no walking (real `execSentence`'s inventory branch).
                clickTable slot.item

            Nothing ->
                case Actor.findAt (game model).currentActorId scenePoint (Actor.actorsInScene (Just scene.id) (game model).actors) of
                    Just target ->
                        case target.zakBehavior of
                            Just table ->
                                clickTable table

                            Nothing ->
                                -- An actor with no Zak table. Every scene
                                -- object gets one (`define_scene`), so
                                -- only a scene no script defined leaves
                                -- one here: no verbs, so no pop-up, and a
                                -- left click gets the old fixed reply.
                                ( if rightClick then
                                    model

                                  else
                                    { model | pendingChanges = nothingHappens model }
                                , Cmd.none
                                )

                    Nothing ->
                        -- Clicked on the floor: a walk, which cancels
                        -- the current action.
                        let
                            changes =
                                case (game model).currentActorId |> Maybe.andThen (\id -> Actor.get id (game model).actors) of
                                    Just hero ->
                                        if Actor.isCloseTo (actorSize model hero) scenePoint hero then
                                            []

                                        else
                                            [ ActorWalkToPosition hero.id scenePoint Nothing
                                            ]

                                    Nothing ->
                                        -- Nobody's selected yet -- no one to walk.
                                        []
                        in
                        ( cancelAction { model | pendingChanges = changes }, Cmd.none )

    else
        ( model, Cmd.none )


{-| The reply to a left click on a JSON-only object (no `define_object`,
so no Zak table to hand `_on_object_clicked`).
-}
nothingHappens : PlayingModel -> List WorldChange
nothingHappens model =
    case (game model).currentActorId of
        Just actorId ->
            [ ActorSay actorId "Nothing happens." [] ]

        Nothing ->
            []


{-| Opens the verb pop-up for `table` (a scene object's or an inventory
item's Zak table), right-clicked at `clickPoint` (screen pixels): asks
Zak's `_verbs_for` for the rows (read-only, like the hover text) and lays
them out (`VerbMenu.open`), with its beep (`verbMenuSound`). No verbs
opens nothing. The hover text is cleared, as real `openVerbsFor` deletes
it.
-}
openVerbMenu : Value -> Vec2 -> PlayingModel -> PlayingModel
openVerbMenu table clickPoint model =
    case Engine.queryGlobal "_verbs_for" [ table ] model.world of
        Ok ( value, state ) ->
            let
                entry row =
                    case ( Zak.getField "verb" row state, Zak.getField "label" row state ) of
                        ( Just (String verb), Just (String label) ) ->
                            Just { verb = verb, label = label }

                        _ ->
                            Nothing

                entries =
                    Zak.items value state
                        |> Maybe.withDefault []
                        |> List.filterMap entry
            in
            case VerbMenu.open screenWidth screenHeight table entries clickPoint of
                Just menu ->
                    { model | verbMenu = Just menu, hoverText = Nothing }
                        |> keepLogs state
                        |> playInterfaceSound verbMenuSound

                Nothing ->
                    { model | verbMenu = Nothing, hoverText = Nothing }
                        |> keepLogs state

        Err message ->
            logError message model


applyChanges : Float -> PlayingModel -> PlayingModel
applyChanges dt model =
    applyChangesHelp dt model.pendingChanges model


{-| Runs the current scene's triggers (`Engine.Trigger`) against the
selected actor's feet, and calls the Zak global `_on_trigger` for each
one they just walked into or out of. Runs after `applyChanges`, so it
sees where the actor is now, a `place_at` included; what the scripts ask
for is applied next frame, as for `_on_actor_arrived`.

Only the selected actor counts, as in TWP, and only while it's in the
current scene.
-}
updateTriggers : PlayingModel -> PlayingModel
updateTriggers model =
    let
        scene =
            Zipper.current (game model).scenes
    in
    case (game model).currentActorId |> Maybe.andThen (\id -> Actor.get id (game model).actors) of
        Just actor ->
            if actor.sceneId == Just scene.id then
                let
                    ( crossings, triggers ) =
                        Trigger.update (Actor.absAnchor (actorSize model actor) actor) (game model).actors (game model).triggers
                in
                List.foldl (callTrigger actor) (updateGame (\g -> { g | triggers = triggers }) model) crossings

            else
                model

        Nothing ->
            model


{-| `_on_trigger(trigger, actor, entered)` for one `Trigger.Crossing`.
-}
callTrigger : Actor -> Trigger.Crossing -> PlayingModel -> PlayingModel
callTrigger actor crossing model =
    let
        ( triggerId, entered ) =
            case crossing of
                Trigger.Entered id ->
                    ( id, True )

                Trigger.Left id ->
                    ( id, False )
    in
    case ( Actor.get triggerId (game model).actors |> Maybe.andThen .zakBehavior, actor.zakBehavior ) of
        ( Just triggerValue, Just actorValue ) ->
            let
                ( changes, world ) =
                    callZak (Engine.sceneThreadsOwner (Zipper.current (game model).scenes).id) "_on_trigger" [ triggerValue, actorValue, Bool entered ] model
            in
            { model | world = world, pendingChanges = model.pendingChanges ++ changes }

        _ ->
            model


{-| Calls the Zak global `_on_animation_trigger(actor, name)` for every
animation frame trigger an actor in the current scene reaches between the
frame at `before` and this one at `now` (`Actor.triggersReached`),
DeloresDev's `_triggerSound` callback: footsteps and other sounds timed
to a frame. `previousActors` are the actors as they were at `before`, to
tell an animation that just replaced another.

Runs before `settleAnimations`, so a trigger on a non-looping
animation's last frame still fires. What the scripts ask for is applied
next frame, as for `_on_trigger`.

-}
fireAnimationTriggers : Posix -> Posix -> Dict ActorId Actor -> PlayingModel -> PlayingModel
fireAnimationTriggers before now previousActors model =
    let
        scene =
            Zipper.current (game model).scenes

        fire actor accum =
            case ( loadedSceneAssets scene accum |> Maybe.andThen (\sceneAssets -> resolveCostumeAssets accum sceneAssets actor), actor.zakBehavior ) of
                ( Just assets, Just actorValue ) ->
                    Actor.triggersReached before now (Dict.get actor.id previousActors |> Maybe.andThen .animation) assets.animations actor
                        |> List.foldl
                            (\name m ->
                                let
                                    ( changes, world ) =
                                        callZak (Engine.sceneThreadsOwner scene.id) "_on_animation_trigger" [ actorValue, String name ] m
                                in
                                { m | world = world, pendingChanges = m.pendingChanges ++ changes }
                            )
                            accum

                _ ->
                    accum
    in
    List.foldl fire model (Actor.actorsInScene (Just scene.id) (game model).actors)


{-| Settles every actor's finished animation (`Actor.settleIfFinished`),
in any scene, with its own assets: its costume's, or its scene's for an
object. Runs after `applyChanges`, so an animation a script just started
is already there, and before `tickZak`, so the scripts see it end
(`Actor.is_animating`, `Thread.wait_while_animating`) on the frame it
does. An actor in no scene, or whose assets aren't loaded, is left as it
is.
-}
settleAnimations : Posix -> PlayingModel -> PlayingModel
settleAnimations time model =
    let
        scenesById =
            Zipper.toList (game model).scenes
                |> List.map (\scene -> ( scene.id, scene ))
                |> Dict.fromList

        settle _ actor =
            actor.sceneId
                |> Maybe.andThen (\sceneId -> Dict.get sceneId scenesById)
                |> Maybe.andThen (\scene -> loadedSceneAssets scene model)
                |> Maybe.andThen (\sceneAssets -> resolveCostumeAssets model sceneAssets actor)
                |> Maybe.map (\assets -> Actor.settleIfFinished time assets.animations actor)
                |> Maybe.withDefault actor
    in
    updateGame (\g -> { g | actors = Dict.map settle g.actors }) model


{-| Refreshes every actor's live-state snapshot and the game's time
(`time()`, `Natives.setTime`), advances every
currently-suspended Zak thread by one scheduler step, then drains and applies
whatever `Engine.Actor`'s natives (`say_line`/`shut_up`/`walk_to`) queued
this tick — the "point 3" effect bridge: `Zak.takeEffects` hands
back plain `Effect`s, `Engine.toWorldChange` decodes each into a real
`WorldChange` (silently dropping anything unrecognized — there's no
script left running by this point to raise an error against), and the
result joins `pendingChanges` the same way a click-driven verb script's
own changes already do.

Real dispatch exists now (`callZak`, this module's own
`_on_object_clicked`/`_on_actor_arrived` call sites), so `model.world`
is no longer threadless from the start the way an earlier version of this
doc claimed — a script can genuinely have a thread suspended
(`Thread.wait_for`/`Thread.join`) by the time this runs on any given
frame.

**`Actor.refreshLiveState (game model).actors` runs first, every frame** — not
just from `callGlobal` at click/arrival time the way it used to be the
only call site for. A thread suspended on something like
`while Actor.is_walking(actor): Thread.wait_for(0) end` (the mechanism
`breakwhilewalking`/`breakwhiletalking`-equivalent Zak sugar would have to
be built from — no such sugar exists yet) resumes here, every tick, and
needs `_is_walking`/`_is_talking` to actually be fresh *this* frame, not
whatever they were at the last click. `(game model).actors` is already this
frame's own updated state by the time `tickZak` runs (last in the
per-frame pipe, after `Motor.update`/arrival-dispatch/`applyChanges`), so
no reordering elsewhere was needed for this to be correct. Safe to call
unconditionally every frame specifically because `Engine.Actor.stampActor`
(what this ultimately calls) reuses each actor's own `_position`/
`_use_position` heap cell in place rather than allocating a fresh one
every call — see `Engine.buildPointTable`'s own doc for why that
mattered here (a real, otherwise-unbounded heap-growth bug, not a
hypothetical one).

Per-thread runtime errors from a bad resume (the thread itself is
dropped by `Zak.tick`) go to the browser console, via
`logError`/`withConsoleLogs`.

-}
tickZak : Float -> PlayingModel -> PlayingModel
tickZak dt model =
    let
        freshState =
            Actor.refreshLiveState (game model).actors model.world
                |> Natives.setTime (game model).gameTime

        ( threadErrors, state1 ) =
            Zak.tick dt freshState

        ( effects, state2 ) =
            Zak.takeEffects state1

        changes =
            List.filterMap Engine.toWorldChange effects
    in
    -- `tick` gives the errors back in the order the threads failed.
    List.foldl (threadErrorMessage >> logError)
        { model | world = state2, pendingChanges = model.pendingChanges ++ changes }
        threadErrors


applyChangesHelp : Float -> List WorldChange -> PlayingModel -> PlayingModel
applyChangesHelp dt changes model =
    case changes of
        change :: rest ->
            case change of
                ActorSay actorId text queued ->
                    let
                        newActors =
                            updateActor actorId (\actor -> Motor.say (Actor.talkColor model.world actor) text queued actor) (game model).actors
                    in
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = newActors }) model)

                ActorWalkToPosition actorId target facing ->
                    let
                        walker =
                            Actor.get actorId (game model).actors

                        size =
                            walker
                                |> Maybe.map (actorSize model)
                                |> Maybe.withDefault (Vector2.vec2 0 0)

                        -- The walker's own scene's: an actor walking in a
                        -- scene other than the one on screen (Dave in the
                        -- Diner) paths through its own walkboxes.
                        regions =
                            walker
                                |> Maybe.andThen .sceneId
                                |> Maybe.andThen (\sceneId -> Zipper.toList (game model).scenes |> List.find (\scene -> scene.id == sceneId))
                                |> Maybe.withDefault (Zipper.current (game model).scenes)
                                |> .walkRegions

                        newActors =
                            updateActor actorId
                                (Actor.walkTo size regions target facing)
                                (game model).actors

                        newModel =
                            updateGame (\g -> { g | actors = newActors }) model
                    in
                    -- If `walkTo` didn't actually start a `Walking`
                    -- motor (already close enough), there's no future
                    -- motor-completion tick to call the Zak-side
                    -- `_on_actor_arrived` with -- call it right here
                    -- instead, same as the other trigger site (`Main.
                    -- elm`'s per-tick loop), unconditionally.
                    case Actor.get actorId newActors of
                        Just actor ->
                            if not (Motor.isWalking actor) then
                                case actor.zakBehavior of
                                    Just targetValue ->
                                        let
                                            ( resolvedChanges, newWorld ) =
                                                callZak (Engine.actionThreadsOwner actorId) "_on_actor_arrived" [ targetValue ] newModel
                                        in
                                        applyChangesHelp dt (resolvedChanges ++ rest) { newModel | world = newWorld }

                                    Nothing ->
                                        applyChangesHelp dt rest newModel

                            else
                                applyChangesHelp dt rest newModel

                        Nothing ->
                            applyChangesHelp dt rest newModel

                ActorWalkToObject actorId targetId ->
                    -- Resolved here, from the live actors, into an
                    -- ordinary walk: the object's use position, or just
                    -- short of a character (`Actor.approach`).
                    case ( Actor.get actorId (game model).actors, Actor.get targetId (game model).actors ) of
                        ( Just walker, Just target ) ->
                            let
                                destination =
                                    Actor.approach (Actor.absAnchor (actorSize model walker) walker) (actorSize model target) target
                            in
                            applyChangesHelp dt (ActorWalkToPosition actorId destination.position destination.facing :: rest) model

                        _ ->
                            applyChangesHelp dt rest model

                ActorStopWalking actorId ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = updateActor actorId Motor.stopWalking g.actors }) model)

                ActorWalkForward actorId distance ->
                    case Actor.get actorId (game model).actors of
                        Just actor ->
                            let
                                size =
                                    actorSize model actor

                                target =
                                    Vector2.add (Actor.absAnchor size actor)
                                        (Vector2.scale distance (Vector2.fromDirection (Actor.shownDirection actor)))
                            in
                            applyChangesHelp dt (ActorWalkToPosition actorId target Nothing :: rest) model

                        Nothing ->
                            applyChangesHelp dt rest model

                ActorSetHotspot actorId rect ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = updateActor actorId (Actor.setHotspot rect) g.actors }) model)

                ActorSetLayerVisible actorId layer visible ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = updateActor actorId (Actor.setLayerVisible layer visible) g.actors }) model)

                ActorSetIgnoresWalkboxes actorId ignoresWalkboxes ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = updateActor actorId (Actor.setIgnoresWalkboxes ignoresWalkboxes) g.actors }) model)

                ActorSetInteractive actorId interactive ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = updateActor actorId (Actor.setInteractive interactive) g.actors }) model)

                ActorSetVisible actorId visible ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = updateActor actorId (Actor.setVisible visible) g.actors }) model)

                ActorSetOffset actorId offset time curve ->
                    -- A time of 0 sets it at once (`Motor.slide`).
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = updateActor actorId (Motor.slide offset time curve) g.actors }) model)

                TriggerDisabled triggerId ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | triggers = Trigger.disable triggerId g.triggers }) model)

                SceneSetAmbientLight sceneId color ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | scenes = Scene.setAmbientLight sceneId color g.scenes }) model)

                SceneEnableLight sceneId lightId on ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | scenes = Scene.enableLight sceneId lightId on g.scenes }) model)

                SceneSetLayerVisible sceneId layer visible ->
                    let
                        -- A layer number the scene doesn't have: most
                        -- likely a typo.
                        warnings =
                            Scene.find sceneId (game model).scenes
                                |> Maybe.andThen (Zipper.current >> Scene.layerWarning layer)
                                |> Maybe.map (\warning -> [ ScriptLog LogWarning ("Scene.set_layer_visible: " ++ warning) ])
                                |> Maybe.withDefault []
                    in
                    applyChangesHelp dt (warnings ++ rest) (updateGame (\g -> { g | scenes = Scene.setLayerVisible sceneId layer visible g.scenes }) model)

                SceneSetWalkboxVisible sceneId name visible ->
                    let
                        -- A name the scene has no walkbox for: most likely
                        -- a typo.
                        warnings =
                            Scene.find sceneId (game model).scenes
                                |> Maybe.andThen (Zipper.current >> Scene.walkboxWarning name)
                                |> Maybe.map (\warning -> [ ScriptLog LogWarning ("Scene.set_walkbox_visible: " ++ warning) ])
                                |> Maybe.withDefault []
                    in
                    applyChangesHelp dt (warnings ++ rest) (updateGame (\g -> { g | scenes = Scene.setWalkboxVisible sceneId name visible g.scenes }) model)

                SceneEnterFrom actorId doorId ->
                    let
                        -- Captured before `scene` below is reassigned to
                        -- the destination scene -- `runExit` needs to
                        -- fire on the scene actually being left, not on
                        -- wherever we're headed.
                        oldScene =
                            Zipper.current (game model).scenes
                    in
                    case Actor.get doorId (game model).actors of
                        Nothing ->
                            -- Stop consuming changes and just show an error
                            { model | pendingChanges = [ ScriptError ("No door with id " ++ String.fromInt doorId) ] }

                        Just door ->
                            case door.sceneId of
                                Just sceneId ->
                                    case Scene.find sceneId (game model).scenes of
                                        Just newScenes ->
                                            let
                                                scene =
                                                    Zipper.current newScenes

                                                ( width, height ) =
                                                    cameraSize (sceneScalingFor (loadedSceneAssets scene model))

                                                -- Where the door puts whoever comes through it.
                                                arrival =
                                                    Actor.resolveUsePlace (actorSize model door) door

                                                -- Snap onto where her feet arrive, then follow her,
                                                -- as TWP's `follow` does on a scene change: no slide
                                                -- from the scene's edge.
                                                newCamera =
                                                    Camera.init width height scene.size.x scene.size.y
                                                        |> Camera.at arrival.position
                                                        |> Camera.follow actorId

                                                size =
                                                    Actor.get actorId (game model).actors
                                                        |> Maybe.map (actorSize model)
                                                        |> Maybe.withDefault (Vector2.vec2 0 0)

                                                newActors =
                                                    updateActor actorId (Actor.placeIntoScene size arrival.position (Direction.opposite arrival.facing) sceneId) (game model).actors

                                                -- Queue changes found in scene "exit" and "enter" scripts.
                                                -- The old scene's threads already stopped when
                                                -- `Scene.enter_from` asked for this change; `runExit`
                                                -- stops those its `exit` starts.
                                                ( exitChanges, world1 ) =
                                                    Scene.runExit oldScene model.world

                                                -- Fresh live state first, with her already in the new
                                                -- scene: at boot this runs before any `tickZak` has
                                                -- stamped anything (the Diner's `move_flame` reads its
                                                -- spots' `_position`).
                                                ( enterChanges, world2 ) =
                                                    world1
                                                        |> Scene.stampCurrent scene
                                                        |> Actor.refreshLiveState newActors
                                                        |> Scene.runEnter scene

                                                nextChanges =
                                                    List.concat [ rest, exitChanges, enterChanges ]
                                            in
                                            applyChangesHelp dt
                                                nextChanges
                                                { model
                                                    | world =
                                                        -- Into `world2`, the world after `exit` and
                                                        -- `enter`: setting these on `model` first
                                                        -- would be lost when `world2` replaces it.
                                                        Zak.updateGame
                                                            (\g ->
                                                                { g
                                                                    | camera = newCamera
                                                                    , scenes = newScenes
                                                                    , actors = newActors

                                                                    -- Every sound not started as global stops, as
                                                                    -- DeloresDev's `_exitRoom` does before the old
                                                                    -- scene's `exit` (`stopLocalSounds()`): what
                                                                    -- `exit` and `enter` start plays on. The engine
                                                                    -- does it, not a script, so no scene change can
                                                                    -- skip it; scripts see it next frame
                                                                    -- (`Sound.syncPlaying`).
                                                                    , sounds = Sound.stopLocal g.sounds

                                                                    -- Armed before the enter changes are applied, as
                                                                    -- DeloresDev arms them before `room.enter()`: an
                                                                    -- `enter` that disables one wins. The old scene's go
                                                                    -- without a leave, as in TWP.
                                                                    , triggers = Trigger.arm world2 scene newActors
                                                                }
                                                            )
                                                            world2

                                                    -- Whatever was under the mouse is in the old scene.
                                                    , hoverText = Nothing
                                                }

                                        Nothing ->
                                            -- Stop consuming changes and just show an error
                                            { model | pendingChanges = [ ScriptError ("Cannot find scene " ++ String.fromInt sceneId ++ " to change to") ] }

                                Nothing ->
                                    -- Stop consuming changes and just show an error
                                    { model | pendingChanges = [ ScriptError ("Door " ++ door.name ++ " is not in scene") ] }

                ActorPlayAnimation actorId animationName loop ->
                    let
                        newActors =
                            updateActor actorId (Actor.setAnimation animationName (Animation.Playing { startTime = (game model).lastFrameTime, loop = loop })) (game model).actors
                    in
                    -- Fire-and-continue, same as ActorSay/ActorWalkToPosition --
                    -- Actor.play_animation/loop_animation have no
                    -- blocking argument at the Zak level at all.
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = newActors }) model)

                ActorSetState actorId state instant ->
                    let
                        playback =
                            if instant then
                                Animation.Settled

                            else
                                Animation.Playing { startTime = (game model).lastFrameTime, loop = False }

                        -- A state its art has no animation for shows
                        -- nothing: most likely a typo (`design/Objects.md`).
                        warnings =
                            Dict.get actorId (game model).actors
                                |> Maybe.andThen (Actor.stateWarning (game model).scenes state)
                                |> Maybe.map (\warning -> [ ScriptLog LogWarning ("Actor.set_state: " ++ warning) ])
                                |> Maybe.withDefault []
                    in
                    -- Fire-and-continue, like ActorPlayAnimation. Applies
                    -- to an object in any scene (all of them are actors from
                    -- load time), so a door's pair can change while unseen.
                    applyChangesHelp dt (warnings ++ rest) (updateGame (\g -> { g | actors = updateActor actorId (Actor.setState state playback) g.actors }) model)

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
                            Dict.insert id (Actor.make id name |> Actor.setZakBehavior value) (game model).actors
                    in
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = newActors }) model)

                SelectActor actorId ->
                    -- `Actor.select`'s own Elm-side half -- the
                    -- Zak-side half (`_current_actor`, readable via
                    -- `Actor.current()`) is already live by the time
                    -- this drains, via `Zak.setGlobal` inside
                    -- the native itself. This is what replaces the old,
                    -- hardcoded `Engine.Actor.heroId` constant.
                    applyChangesHelp dt rest (updateGame (\g -> { g | currentActorId = Just actorId }) model)

                ActorPlaceAtPosition actorId sceneId pos facing ->
                    let
                        place a =
                            Motor.stopWalking a
                                |> Actor.placeIntoScene (actorSize model a) pos (Maybe.withDefault a.direction facing) sceneId

                        newActors =
                            updateActor actorId place (game model).actors
                    in
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = newActors }) model)

                ActorPlaceAtObject actorId sceneId targetId ->
                    -- Resolved here, from the live target, into an
                    -- ordinary placement: its use position, facing its
                    -- use direction (`Actor.resolveUsePlace`).
                    case Actor.get targetId (game model).actors of
                        Just target ->
                            let
                                use =
                                    Actor.resolveUsePlace (actorSize model target) target
                            in
                            applyChangesHelp dt (ActorPlaceAtPosition actorId sceneId use.position (Just use.facing) :: rest) model

                        Nothing ->
                            applyChangesHelp dt rest model

                ActorSetCostume actorId name ->
                    let
                        newActors =
                            updateActor actorId (Actor.setCostume name) (game model).actors
                    in
                    -- Fire-and-continue, same as ActorPlayAnimation --
                    -- Actor.set_costume has no blocking argument at the
                    -- Zak level either. No fetch to trigger here any
                    -- more, either -- every costume `name` could ever
                    -- name is already `Loaded` in `model.costumes`
                    -- (see `LoadingModel`), so this is a pure state change.
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = newActors }) model)

                ActorSetUsePosition actorId targetId ->
                    -- Copied here, from the live target, as a place that
                    -- stays put while the actor walks.
                    case Actor.get targetId (game model).actors of
                        Just target ->
                            let
                                place =
                                    Actor.resolveUsePlace (actorSize model target) target
                            in
                            applyChangesHelp dt rest (updateGame (\g -> { g | actors = updateActor actorId (Actor.setUsePlace (Actor.Fixed place)) g.actors }) model)

                        Nothing ->
                            applyChangesHelp dt rest model

                ActorLockFacing actorId lock ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = updateActor actorId (Actor.setFacingLock lock) g.actors }) model)

                ActorSetDirection actorId direction ->
                    let
                        newActors =
                            updateActor actorId (Actor.setDirection direction) (game model).actors
                    in
                    applyChangesHelp dt rest (updateGame (\g -> { g | actors = newActors }) model)

                ScriptError message ->
                    applyChangesHelp dt rest (logError message model)

                ScriptLog level message ->
                    applyChangesHelp dt rest (logMessage level message model)

                SilenceAllActors ->
                    applyChangesHelp dt
                        rest
                        (updateGame (\g -> { g | actors = Dict.map (\_ -> Motor.silence) g.actors }) model)

                StartFx fx ->
                    applyChangesHelp dt rest (setFx fx model)

                SoundPlay request ->
                    applyChangesHelp dt rest (playSound (soundTime dt model) request model)

                SoundStop handle ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | sounds = Sound.stop handle g.sounds }) model)

                SoundFinish handle ->
                    applyChangesHelp dt rest (updateGame (\g -> { g | sounds = Sound.finish handle (soundTime dt model) g.sounds }) model)

        [] ->
            -- No more changes to apply
            { model | pendingChanges = [] }


{-| The handles of the sounds waiting in `changes` to start: a script
already holds them, and they count as playing (`Sound.syncPlaying`).
-}
queuedSoundHandles : List WorldChange -> List Int
queuedSoundHandles changes =
    List.filterMap
        (\change ->
            case change of
                SoundPlay request ->
                    Just request.handle

                _ ->
                    Nothing
        )
        changes


{-| When a change applied this frame takes effect: the frame's own time,
not the last one's, or a sound would start a frame's worth into its file.
-}
soundTime : Float -> PlayingModel -> Posix
soundTime dt model =
    Time.millisToPosix (Time.posixToMillis (game model).lastFrameTime + round (dt * 1000))


{-| Starts a sound a script asked for (`Sound.play`), or an interface one
(`playInterfaceSound`). One that can't start (no table, an unknown event)
is logged and marked stopped at once, so a script waiting on it doesn't
wait forever.
-}
playSound : Posix -> { handle : Int, event : String, global : Bool, attachedTo : Maybe ActorId } -> PlayingModel -> PlayingModel
playSound now request model =
    let
        failed message =
            { model | world = Sound.markStopped request.handle model.world }
                |> (message |> Maybe.map (logMessage LogWarning) |> Maybe.withDefault identity)
    in
    case model.soundAssets.table of
        Assets.Loaded table ->
            case Sound.play table request now (game model).sounds of
                Ok sounds ->
                    updateGame (\g -> { g | sounds = sounds }) model

                Err message ->
                    failed (Just message)

        -- No table: the game plays silently, already warned about.
        _ ->
            failed Nothing


toScenePoint point scaling camera =
    point
        |> Vector2.fromTuple
        |> Vector2.scale (1 / scaling)
        |> Vector2.add (Camera.translation camera)


view model =
    case model of
        Playing model_ ->
            playingView model_

        Loading loading ->
            H.main_ []
                [ H.div [ A.class "loading" ]
                    [ H.text ("Loading " ++ String.fromInt loading.loaded ++ " / " ++ String.fromInt (loadingTotal loading)) ]
                ]

        BootFailed message ->
            H.main_ []
                [ H.div [ A.class "loading" ] [ H.text message ]
                ]


{-| Every file the loading screen waits for: `Manifest`'s, plus the
small sounds once the table says which they are.
-}
loadingTotal : LoadingModel -> Int
loadingTotal loading =
    case loading.soundAssets.table of
        Assets.Loaded table ->
            Manifest.totalFiles + List.length (Sound.smallFiles table)

        _ ->
            Manifest.totalFiles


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


{-| `Mouse.onDown MousePressed`, plus the browser's click count
(`MouseEvent.detail`), which `Mouse.Event` leaves out: the system's own
double-click timing decides when a press is a double-click's second one.
-}
onMousePressed : H.Attribute Msg
onMousePressed =
    Decode.map2 MousePressed Mouse.eventDecoder (Decode.field "detail" Decode.int)
        |> Decode.map (\msg -> { message = msg, stopPropagation = False, preventDefault = True })
        |> Events.custom "mousedown"


{-| Resolves an actor's own costume assets for this frame, from whichever
source its kind uses (`Engine.isObject`, the id range):

  - a scene object's animations come from its scene's JSON
    (`ObjectEntry.animations`, found by name in the current scene's
    `sceneAssets.scene.objects`), drawn with that scene's already-loaded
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
        Actor.costumeName model.world actor |> Maybe.andThen (\name -> loadedCostumeAssets name model)


{-| An actor's own entities for this frame -- resolves its `CostumeAssets`
(`resolveCostumeAssets`, covering both a fetched costume and a scene's own
object animations) then delegates the actual entity-building to
`Engine.Actor.toEntity`, the same "resolve which assets apply here,
build entities in `Engine.*`" split `Engine.Scene`'s own old `frameEntity`/
`objectEntity` already established. `[]` whenever nothing resolves at
all -- no costume field on this actor's `zakBehavior`, no matching scene
object with animations either, or the resolved costume's assets haven't
finished loading yet. Called once per actor in the current scene
(`sceneView`), so any actor with a real costume -- fetched or
scene-embedded -- gets full rendering "for free," costumed actor and
object alike.

Also resolves the real, scene-driven render scale here -- `Engine.Scene.
scaleAt`, fed `sceneAssets.scene.scaling` (parsed via `Scene.parseScaling`
-- already normalized into this codebase's own top-down convention at
conversion time, `scripts/convert_wimpy.py`, so no `sceneHeight` needed
here anymore) and this actor's own anchor Y (`pivot.y`, below) -- not raw
`actor.position`, which differs from the anchor by a real, non-trivial
amount for the default anchor, at the feet.

`pivot` (`Actor.absAnchor size actor`, the "where this actor is actually
standing" point `walkTo`/`isCloseTo`/`SceneEnterFrom` already use) is passed
through to `Engine.Actor.toEntity` alongside `scale` itself, not just
used for the scale-curve lookup above -- `scale` needs to pivot around
this exact same point when it's actually applied to the sprite
(`Engine.Sprite.toEntity`, via `Engine.Actor.toEntity`), or a scaled actor's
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

                -- One tint for the whole actor, taken at its feet, as
                -- DeloresDev does (`Engine.Lighting`); white, which leaves
                -- the art unchanged, for an actor that isn't lit.
                tint =
                    if actor.useLighting then
                        Lighting.tintAt (game model).lastFrameTime sceneAssets.scene.lighting pivot

                    else
                        Color.white
            in
            Actor.toEntity projectionMatrix camera tint (game model).lastFrameTime costumeAssets scale pivot actor

        Nothing ->
            []


sceneView : PlayingModel -> Html Msg
sceneView model =
    let
        scene =
            Zipper.current (game model).scenes

        -- A scene whose real `Scene`/`SpriteSheet`/`Texture` have all
        -- loaded renders via one fully z-sorted WebGL canvas (`Engine
        -- .Scene.entitiesWithZOrder`, combined with Delores's own entity
        -- and `Fx`'s own entities). Every other scene (no matching
        -- `Scene` at all) draws nothing here -- can't happen once
        -- `Playing` (every scene in `Manifest.scenes` is `Loaded` before
        -- boot even runs), kept as a total case only because `LoadStatus`
        -- itself still has to be pattern-matched.
        maybeSceneAssets =
            loadedSceneAssets scene model

        -- The fixed screen (`screenWidth`/`screenHeight`) in real
        -- pixels: the WebGL canvas' own backing buffer, and (see below)
        -- this wrapper's own CSS box. `width`/`height` are the camera
        -- window in scene-space pixels, at the current scene's own scale.
        scaling =
            sceneScalingFor maybeSceneAssets

        ( width, height ) =
            cameraSize scaling

        physicalWidth =
            round screenWidth

        physicalHeight =
            round screenHeight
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
        , onMousePressed
        , Mouse.onUp MouseReleased
        , Mouse.onWithOptions "contextmenu" mouseOptions MouseRightClicked
        , Mouse.onMove MouseMoved
        , Mouse.onLeave (\_ -> MouseLeft)
        ]
        (List.concat
            [ case maybeSceneAssets of
                Just assets ->
                    let
                        cameraOffset =
                            Camera.translation (game model).camera

                        projectionMatrix =
                            projection width height

                        -- The scene itself as one z-sorted list -- the scene's
                        -- own layer entities and every actor's own entities in
                        -- this scene (costumed characters *and* objects
                        -- alike, both routed through `actorEntities`/
                        -- `Engine.Actor.toEntity` -- see that function's
                        -- own doc), sorted together by their shared numeric
                        -- sort key -- then `SceneFx`'s own full-screen
                        -- overlay entities, always drawn last.
                        --
                        -- The inventory row (`Engine.Ui.Inventory`) goes
                        -- between the two: on top of the scene, under the
                        -- screen transitions. It's in screen pixels, not
                        -- scene units, hence its own projection.
                        sortedEntities list =
                            list |> List.sortBy Tuple.first |> List.map Tuple.second

                        -- A dragged item's icon follows the mouse, on top
                        -- of the row; its own slot keeps showing it too,
                        -- as in DeloresDev.
                        draggedIcon =
                            Drag.dragged model.drag
                                |> Maybe.map (\( slot, at ) -> [ { slot | center = at } ])
                                |> Maybe.withDefault []

                        inventoryEntities =
                            case inventoryAssets model of
                                Just ( _, inventoryTexture ) ->
                                    Inventory.entities (projection (toFloat physicalWidth) (toFloat physicalHeight)) inventoryTexture (model.inventory ++ draggedIcon)

                                Nothing ->
                                    []

                        -- Background tiles are never lit: their art is
                        -- already painted with the scene's lighting (see
                        -- `design/Lighting.md`). Actors pick their own tint
                        -- (`actorEntities`, `Engine.Lighting`).
                        entities =
                            sortedEntities
                                (Scene.entitiesWithZOrder projectionMatrix cameraOffset assets.texture (Scene.shownLayerMeshes scene assets.layerMeshes)
                                    ++ List.concatMap (actorEntities projectionMatrix cameraOffset model assets) (List.filter .visible (Actor.actorsInScene (Just scene.id) (game model).actors))
                                )
                                ++ inventoryEntities
                                ++ sortedEntities (SceneFx.entitiesWithZOrder projectionMatrix width height (game model).fx)
                    in
                    [ webglLayer physicalWidth physicalHeight entities ]

                Nothing ->
                    []
            , model.hoverText |> Maybe.map HoverText.view |> Maybe.map List.singleton |> Maybe.withDefault []
            , model.verbMenu |> Maybe.map VerbMenu.view |> Maybe.map List.singleton |> Maybe.withDefault []
            , viewSayLines model
            , if model.showDebugOverlay then
                DebugOverlay.view
                    { scaling = scaling, translation = Camera.translation (game model).camera, actorSize = actorSize model }
                    scene
                    (List.filter .visible (Actor.actorsInScene (Just scene.id) (game model).actors))

              else
                []
            ]
        )


{-| An orthographic projection mapping scene-space pixels (top-left
origin, X right, Y down -- the same logical `width`x`height` camera
window `Camera`/the `Canvas` group already render into) to WebGL clip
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
leaves below it (`.scene__canvas canvas`'s own CSS rule already sets this
via `app.css`, since this canvas is a descendant of the
`scene__canvas`-classed wrapper).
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


viewSayLines : PlayingModel -> List (Html Msg)
viewSayLines model =
    SayLine.view
        (sceneScalingFor (loadedSceneAssets (Zipper.current (game model).scenes) model))
        (Camera.translation (game model).camera)
        (Actor.actorsInScene (Just (Zipper.current (game model).scenes).id) (game model).actors)


{-| The debug keys, each only on its own, so a held key doesn't repeat
it (`repeat`) and browser shortcuts like Cmd-D are left alone: `d`
toggles the debug overlay (`Engine.Ui.DebugOverlay`).
-}
debugKey : Decode.Decoder Msg
debugKey =
    Decode.map5
        (\key repeat ctrl meta alt ->
            if repeat || ctrl || meta || alt then
                Nothing

            else
                case key of
                    "d" ->
                        Just DebugOverlayToggled

                    _ ->
                        Nothing
        )
        (Decode.field "key" Decode.string)
        (Decode.field "repeat" Decode.bool)
        (Decode.field "ctrlKey" Decode.bool)
        (Decode.field "metaKey" Decode.bool)
        (Decode.field "altKey" Decode.bool)
        |> Decode.andThen
            (\debugMsg ->
                case debugMsg of
                    Just msg ->
                        Decode.succeed msg

                    Nothing ->
                        Decode.fail "not a debug key"
            )


{-| What `elm-audio` plays, declared like `view`: `Engine.Sound`'s playing
sounds whose files have loaded, positional ones by their actor's distance
from the camera.
-}
audio : Model -> Audio
audio model =
    case model of
        Playing playing ->
            Sound.toAudio
                { source =
                    \file ->
                        case Dict.get file playing.soundAssets.files of
                            Just (Assets.Loaded source) ->
                                Just source

                            _ ->
                                Nothing
                , distance = cameraDistance playing
                }
                (game playing).sounds

        _ ->
            Audio.silence


{-| How far an actor is from the camera's center, across, in screen
widths: `Nothing` if it isn't in the current scene.
-}
cameraDistance : PlayingModel -> ActorId -> Maybe Float
cameraDistance model actorId =
    Dict.get actorId (game model).actors
        |> Maybe.andThen
            (\actor ->
                if actor.sceneId == Just (Zipper.current (game model).scenes).id then
                    Just ((actor.position.x - (game model).camera.center.x) / (game model).camera.width)

                else
                    Nothing
            )


subscriptions : Model -> Sub Msg
subscriptions model =
    case model of
        Playing _ ->
            Sub.batch
                [ E.onAnimationFrame AnimationFrame
                , E.onKeyDown debugKey
                ]

        Loading _ ->
            Sub.none

        BootFailed _ ->
            Sub.none


{-| `Browser.element` plus `elm-audio`: the `audio` function declares what
plays, and `withSoundLoads` fetches what it needs. Nothing else here
reads `AudioData`: durations come from the sound table.
-}
main : Program () (Audio.Model Msg Model) (Audio.Msg Msg)
main =
    Audio.elementWithAudio
        { init = init >> withSoundLoads
        , view = \_ model -> view model
        , update = \_ msg model -> update msg model |> withSoundLoads
        , subscriptions = \_ model -> subscriptions model
        , audio = \_ model -> audio model
        , audioPort = { toJS = audioPortToJS, fromJS = audioPortFromJS }
        }
