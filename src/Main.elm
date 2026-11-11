port module Main exposing (main)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Audio exposing (Audio)
import Browser.Dom as Dom
import Browser.Events as E
import Color exposing (Color)
import Dict exposing (Dict)
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Animation as Animation exposing (Costume)
import Engine.Assets as Assets exposing (LoadStatus)
import Engine.Boot as Boot
import Engine.Callback as Callback exposing (Callback)
import Engine.Camera as Camera exposing (Camera)
import Engine.Conversation as Conversation
import Engine.Cutscene as Cutscene
import Engine.Direction as Direction exposing (Direction(..))
import Engine.Game as Game exposing (Game, Input(..))
import Engine.Lighting as Lighting
import Engine.Options as Options exposing (Options)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Cutscene as CutsceneNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Natives.Sound as SoundNatives
import Engine.Natives.Thread as ThreadNatives
import Engine.Natives.Yack as YackNatives
import Engine.SaveGame as SaveGame
import Engine.Scene as Scene exposing (Scene)
import Engine.SceneFx as SceneFx
import Engine.Sound as Sound
import Engine.SpriteSheet as SpriteSheet exposing (SpriteSheet)
import Engine.Ui.Button as Button
import Engine.Ui.ChoiceMenu as ChoiceMenu
import Engine.Ui.DebugOverlay as DebugOverlay
import Engine.Ui.Drag as Drag exposing (Drag)
import Engine.Ui.HoverText as HoverText exposing (HoverText)
import Engine.Ui.Inspector as Inspector
import Engine.Ui.Inventory as Inventory
import Engine.Ui.Options as OptionsDialog
import Engine.Ui.SayLine as SayLine
import Engine.Ui.SceneText as SceneText
import Engine.Ui.VerbMenu as VerbMenu exposing (VerbMenu)
import Engine.Yack.Compiler as Compiler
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
import Settings
import Task
import Time exposing (Posix)
import WebGL
import WebGL.Texture as Texture
import Zak exposing (LogLevel(..), Value(..), World)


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


{-| The interface sounds, DeloresDev's `hover_beep` setting (on by
default, `Settings.dinky:68`): a beep when the hover text moves to a new
object, a dragged item's target included, and one when the verb pop-up
opens. They're sounds as `delores/Sounds.zak` defines them
(`hover_object`, `open_verb_menu`): Elm plays them itself, since the hover
text and the verb pop-up are Elm's (`playInterfaceSound`).
-}
hoverSound : String
hoverSound =
    "ui/hover_object.mp3"


verbMenuSound : String
verbMenuSound =
    "ui/open_verb_menu.mp3"


{-| The game's sounds, with their lengths (`Manifest.sounds`).
-}
soundLengths : Sound.Lengths
soundLengths =
    Dict.fromList Manifest.sounds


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

    -- Console lines waiting for `withConsoleLogs`, oldest first: a
    -- script's own `Debug.log*` (`drainZakLogs`) and the engine's
    -- own messages (`logMessage`).
    , consoleLogs : List ( LogLevel, String )

    -- Whether `Engine.Ui.DebugOverlay` is drawn over the scene, with the
    -- inspector (`Engine.Ui.Inspector`) beside it; the `d` key toggles
    -- both (`shortcutKey`).
    , showDebugOverlay : Bool

    -- The actor the inspector shows, picked by its name tag in the debug
    -- overlay, and dropped on leaving the scene (`dropOnSceneChange`).
    , selectedActor : Maybe ActorId

    -- The inspector's tab: the scene's to start with, the actor's once
    -- one is picked.
    , inspectorTab : Inspector.Tab

    -- Whether the options dialog (`Engine.Ui.Options`) is open: the `o`
    -- key opens it (`shortcutKey`), and it tells when it closes.
    , optionsOpen : Bool

    -- The scripts' world, which carries the game they act on: the
    -- actors, the scenes, the camera, the sounds playing (`Engine.Game`,
    -- read with `game`, changed with `updateGame`).
    , world : World Game

    -- The sound table and the MP3s loaded so far: the small ones from
    -- boot, the big ones as they're first played (`withSoundLoads`).
    , soundAssets : SoundAssets

    -- Rendering assets for every sprite sheet in `Manifest`, all loaded
    -- upfront (see `LoadingModel`) before `Playing` is ever reached. The
    -- scenes and the costumes themselves are the game's (`Engine.Game`).
    -- `spriteSheets`/`textures` are keyed by *sheet name*
    -- (`Scene.sheet` / `Costume.sheet`): a `SpriteSheet`/`Texture` is
    -- identified by its own sheet, not by whichever scene or costume
    -- happens to reference it, and real sheet names never collide across
    -- the two uses (no scene named `"Delores"`, no costume sheet named
    -- `"Diner"`). `sceneAssetsFor`/`sheetAssetsFor` join them on
    -- lookup instead of storing them pre-joined. Plain values: `Playing`
    -- starts only once every one of them has loaded, so a lookup fails
    -- only on a name the game doesn't have.
    , spriteSheets : Dict String SpriteSheet
    , textures : Dict String Texture.Texture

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
    , texture : Texture.Texture
    , layerMeshes : List Scene.LayerMesh
    }


{-| `scene`'s `SceneAssets`: the `SpriteSheet` and `Texture` its `sheet`
names. `Nothing` only for a sheet the game doesn't have. Every scene is
itself already decoded by the time the game is `Playing` (it's one of
`(game model).scenes`); only its sheet's assets are looked up.
-}
sceneAssetsFor : Scene -> PlayingModel -> Maybe SceneAssets
sceneAssetsFor scene model =
    Maybe.map2
        (\spriteSheet texture ->
            SceneAssets scene spriteSheet texture (Dict.get scene.name model.sceneLayerMeshes |> Maybe.withDefault [])
        )
        (Dict.get scene.sheet model.spriteSheets)
        (Dict.get scene.sheet model.textures)


{-| The sprite sheet and texture named `sheet`, an actor's costume's
(`costume.sheet`), looked up in the same sheet-keyed
`spriteSheets`/`textures` a scene looks its own sheet up in. `Nothing`
for a sheet the game doesn't have, such as an empty costume's.
-}
sheetAssetsFor : String -> PlayingModel -> Maybe Actor.SheetAssets
sheetAssetsFor sheet model =
    Maybe.map2 Actor.SheetAssets
        (Dict.get sheet model.spriteSheets)
        (Dict.get sheet model.textures)


{-| Whether `actor` is to be shown in `scene`: anything a script didn't
hide (`Actor.hide`), spots and triggers included, which aren't drawn but
the debug overlay shows, unless it's on a layer a script has hidden
(`Scene.isLayerShown`).
-}
shownIn : Scene -> Actor -> Bool
shownIn scene actor =
    (not (Actor.isDrawn actor) || Actor.isVisible actor)
        && Scene.isLayerShown (Actor.sceneLayerOf actor) scene


{-| Runs the game's callback, such as `Game.on_actor_arrived`, as a
thread `owner` owns, if the game set it (`Callback.run`).
-}
runCallback : Zak.ThreadOwner -> Callback -> List Value -> PlayingModel -> PlayingModel
runCallback owner callback args model =
    { model | world = Callback.run owner callback args model.world }


{-| The selected actor's action (`Actor.actionThreadsOwner`): what a click
starts. The game's before anyone is selected.
-}
selectedAction : PlayingModel -> Zak.ThreadOwner
selectedAction model =
    (game model).currentActorId
        |> Maybe.map Actor.actionThreadsOwner
        |> Maybe.withDefault Boot.gameThreadsOwner


{-| Stops the selected actor's current action: a new sentence, or a walk,
replaces it (DeloresDev's `_verb_tid` and `cancelSentence`). Only the
player's input does this; a script's own walk doesn't.
-}
cancelAction : PlayingModel -> PlayingModel
cancelAction model =
    case (game model).currentActorId of
        Just actorId ->
            { model | world = Zak.stopThreads (Actor.actionThreadsOwner actorId) model.world }

        Nothing ->
            model


{-| Whether the player's clicks on the scene and the inventory do
nothing: the input (`Engine.Game.input`) is anything but `InputOn`.
-}
isInputOff : PlayingModel -> Bool
isInputOff model =
    Game.isInputOff model.world


{-| While input is off (`isInputOff`), closes the verb pop-up and clears
the hover text, as DeloresDev's `inputOff` does with
`cancelAllInteractions()`. Every frame, so it also catches a block that
starts while the pop-up is open, from a trigger or a scene's `enter`.
-}
dropInteractionsWhileLocked : PlayingModel -> PlayingModel
dropInteractionsWhileLocked model =
    if isInputOff model then
        { model | verbMenu = Nothing, hoverText = Nothing, drag = Drag.none }

    else
        model


{-| Applies `fn` to the actor with id `id` in `actors` (the model's), if
there is one.
-}
updateActor : ActorId -> (Actor -> Actor) -> Dict ActorId Actor -> Dict ActorId Actor
updateActor id fn actors =
    Dict.update id (Maybe.map fn) actors



-- Every rendering asset (`spriteSheets`/`textures`/
-- `costumes`, and the scenes themselves) is loaded upfront, in full, before `Playing` is
-- ever reached (see `Manifest.elm`/`LoadingModel`) -- so unlike the
-- lazy, discover-as-Zak-runs fetch cascade this used to be, nothing
-- here ever triggers a fetch mid-game any more.
-- `sceneAssetsFor`/`sheetAssetsFor` (above) are plain lookups against
-- dicts of loaded assets.


{-| The game's MP3s, by their path under `Sounds/`, as far as they've
loaded. Sounds never block the game: a file that fails to load is logged
and stays silent.
-}
type alias SoundAssets =
    Dict String (LoadStatus Audio.Source)


type Model
    = Loading LoadingModel
    | Playing PlayingModel
    | BootFailed String


{-| Every real game asset (`Manifest.sources`/`.scenes`/`.spriteSheetData`/
`.textures`/`.costumes`/`.yacks`) is fetched here, all at once, upfront -- unlike
the old lazy/discover-as-Zak-runs approach, nothing about which files are
needed is inferred from live Zak/actor state any more: `Manifest.elm`
(generated by `scripts/manifest.py` walking `delores/`) already lists every
real file that exists. `loaded` counts `*Received` messages so far, for a
simple "N / `Manifest.totalFiles`" progress display; `tryStartPlaying`
only actually starts the game once every one of the six dicts below is
fully `Loaded`.

The scenes' objects (`Game.init`) plus whatever `Engine.Boot.run` creates
by running Zak (real, scripted actors like Delores/Coroner -- see
`Actor.define`, `Engine.Natives.Actor`) together build every actor
`PlayingModel` starts with; there's no hand-authored `World.actors` list
at all anymore. `storedSave` is this game's saved game, if the browser has
one (`game.html` reads it before the app starts): `startPlaying` loads it
over the booted world instead of starting a new game
(`design/Save Games.md`). `storedOptions` are the player's options the
browser keeps (`Engine.Options`), the defaults if it has none:
`startPlaying` gives them to the game.

-}
type alias LoadingModel =
    { loaded : Int
    , sources : Dict String (LoadStatus String)
    , scenes : Dict String (LoadStatus Scene)
    , spriteSheetData : Dict String (LoadStatus SpriteSheet)
    , textures : Dict String (LoadStatus Texture.Texture)
    , costumes : Dict String (LoadStatus Costume)
    , yacks : Dict String (LoadStatus String)
    , soundAssets : SoundAssets
    , storedSave : Maybe String
    , storedOptions : Options
    }


{-| `flags` holds what `game.html` found in `localStorage`, by game
folder: the saves (`saves`) and the player's options (`options`), each
stored as JSON. This game's are `Manifest.baseFolder`'s (`storedForThisGame`).
Anything else is no save, and the default options.
-}
init : Decode.Value -> ( Model, Cmd Msg )
init flags =
    let
        ( sources, sourcesCmd ) =
            Assets.startAll Manifest.sources
                (\key path -> Assets.fetchText path (SourceReceived key))

        ( scenes, scenesCmd ) =
            Assets.startAll Manifest.scenes
                (\key path -> Assets.fetchJson path Scene.codec (SceneReceived key))

        ( spriteSheetData, spriteSheetDataCmd ) =
            Assets.startAll Manifest.spriteSheetData
                (\key path -> Assets.fetchJson path SpriteSheet.codec (SpriteSheetDataReceived key))

        ( textures, texturesCmd ) =
            Assets.startAll Manifest.textures
                (\key path -> Assets.fetchTexture path (TextureReceived key))

        ( costumes, costumesCmd ) =
            Assets.startAll Manifest.costumes
                (\key path -> Assets.fetchJson path Animation.costumeCodec (CostumeReceived key))

        ( yacks, yacksCmd ) =
            Assets.startAll Manifest.yacks
                (\key path -> Assets.fetchText path (YackReceived key))
    in
    ( Loading
        { loaded = 0
        , sources = sources
        , scenes = scenes
        , spriteSheetData = spriteSheetData
        , textures = textures
        , costumes = costumes
        , yacks = yacks
        , soundAssets = Dict.empty
        , storedSave = storedForThisGame "saves" flags
        , storedOptions =
            storedForThisGame "options" flags
                |> Maybe.map Options.decode
                |> Maybe.withDefault Options.default
        }
    , Cmd.batch
        [ sourcesCmd
        , scenesCmd
        , spriteSheetDataCmd
        , texturesCmd
        , costumesCmd
        , yacksCmd
        ]
    )


{-| This game's entry in `flags`' `field`, a JSON string by game folder.
-}
storedForThisGame : String -> Decode.Value -> Maybe String
storedForThisGame field flags =
    Decode.decodeValue (Decode.field field (Decode.dict Decode.string)) flags
        |> Result.toMaybe
        |> Maybe.andThen (Dict.get Manifest.baseFolder)


{-| Every loaded scene, after `Scene.void`, the current one: the game
starts in no scene, and the boot scripts enter the first real one
(`Scene.enter_from`). `Bank` (a real asset with no matching
`.zak`/`define_scene`) rides along harmlessly -- it just never gets Zak
behavior attached.
-}
buildScenes : Dict String Scene -> Zipper Scene
buildScenes scenes =
    Zipper.fromCons Scene.void (Dict.values scenes)


{-| The costumes, each with its size in pixels (`Costume.size`): its
sheet's frame size. One whose sheet didn't load keeps its zero.
-}
withSizes : Dict String SpriteSheet -> Dict String Costume -> Dict String Costume
withSizes spriteSheets =
    Dict.map
        (\_ costume ->
            case Dict.get costume.sheet spriteSheets |> Maybe.andThen SpriteSheet.sourceSize of
                Just sheetSize ->
                    { costume | size = sheetSize }

                Nothing ->
                    costume
        )


initPlaying : Dict String Scene -> Dict String SpriteSheet -> Dict String Texture.Texture -> Dict String Costume -> Dict String String -> List String -> PlayingModel
initPlaying scenes spriteSheetData textures costumes sourceTexts yackNames =
    let
        -- Its sounds' seed and its time are set for real in
        -- `startPlaying`. The camera is over the void scene the game
        -- starts in: the first `Scene.enter_from` (from the boot scripts,
        -- run in `startPlaying`) builds the real one.
        initialGame =
            Game.init (buildScenes scenes) (Camera.init Scene.void) (withSizes spriteSheetData costumes)

        world =
            Zak.init initialGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ SoundNatives.natives ++ ThreadNatives.natives ++ CutsceneNatives.natives ++ YackNatives.natives yackNames ++ Boot.natives sourceTexts)
                |> Zak.setThreadOwner Boot.gameThreadsOwner
    in
    { hoverText = Nothing
    , inventory = []
    , verbMenu = Nothing
    , drag = Drag.none
    , consoleLogs = []
    , showDebugOverlay = False
    , selectedActor = Nothing
    , inspectorTab = Inspector.SceneTab
    , optionsOpen = False
    , world = world
    , soundAssets = Dict.empty

    -- Every scene/costume, not just the starting one, is already loaded
    -- here -- `loading`'s own five dicts are the entirety of `Manifest`,
    -- so there's nothing left to fetch lazily once `Playing` starts.
    , spriteSheets = spriteSheetData
    , textures = textures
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
    | TextureReceived String (Result Texture.Error Texture.Texture)
    | CostumeReceived String (Result Http.Error Costume)
    | YackReceived String (Result Http.Error String)
    | SoundReceived String (Result Audio.LoadError Audio.Source)
    | ReadyToPlay Posix
    | DebugOverlayToggled
    | DebugActorSelected ActorId
    | InspectorTabPicked Inspector.Tab (Task.Task Dom.Error ())
    | InspectorTabFocused (Result Dom.Error ())
    | OptionsOpened
      -- A press on the options button, by its mouse button
      -- (`viewOptionsButton`).
    | OptionsButtonPressed Int
    | OptionsClosed
    | OptionsChanged OptionsDialog.Msg
      -- The options' "Restart game": this game's save goes, and the page
      -- reloads into a new game.
    | RestartChosen
      -- A conversation's choice, by slot: a click on the menu or its
      -- number key.
    | ChoicePicked Int
      -- A verb pop-up row clicked, by its verb (`Engine.Ui.VerbMenu`).
    | VerbChosen String
      -- A press on a verb pop-up row, kept from the scene, which would
      -- close the pop-up before the row's click.
    | VerbRowPressed
      -- ESC: skips the cutscene that's running, if the player may, or
      -- leaves the close-up on screen.
    | EscapePressed
      -- A press on the close-up's back button, by its mouse button
      -- (`viewBackButton`).
    | BackButtonPressed Int
      -- `.`: skips the lines on screen, one each.
    | LinesSkipped


{-| Every console line goes out as _one_ ordered list per call, not
one call per entry: `Cmd.batch` doesn't promise same-order dispatch for
independently-mapped port calls, and in a real browser one-call-per-entry
came back in reverse order. `game.html` subscribes and iterates the list
in order, calling `console[entry.level](entry.message)`.
-}
port logToConsole : List { level : String, message : String } -> Cmd msg


{-| `elm-audio`'s two ports (the names are fixed by the package), served
by `misc/elm-audio.js`'s `startAudio(app)` in `game.html`.
-}
port audioPortToJS : Encode.Value -> Cmd msg


port audioPortFromJS : (Decode.Value -> msg) -> Sub msg


{-| Opens a `<dialog>`, by its id, as a modal (`showModal()`), which Elm
can't call itself: `game.html` subscribes.
-}
port showModal : String -> Cmd msg


{-| Stores `json`, a saved game (`Engine.SaveGame.encode`), as `game`'s
one save, over the one before: `game.html` writes it to `localStorage`.
-}
port writeSave : { game : String, json : String } -> Cmd msg


{-| Stores `json`, the player's options (`Engine.Options.encode`), as
`game`'s, over the ones before: `game.html` writes them to `localStorage`.
-}
port writeOptions : { game : String, json : String } -> Cmd msg


{-| Deletes `game`'s save and reloads the page, which then starts a new
game: `game.html` does both.
-}
port restartGame : String -> Cmd msg


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case model of
        Loading loading ->
            -- Also drained here: the boot transition (`Boot.zak`'s own
            -- `boot()` and `new_game()`) runs Zak and lands in `Playing`
            -- from this branch.
            loadingUpdate msg loading
                |> withConsoleLogs

        Playing model_ ->
            let
                ( newModel, newMsg ) =
                    playingUpdate msg model_
                        |> Tuple.mapFirst (dropOnSceneChange model_ >> drainZakLogs)

                ( saved, saveCmd ) =
                    takeCheckpoint newModel
            in
            ( Playing saved, Cmd.batch [ newMsg, saveCmd ] )
                |> withConsoleLogs

        BootFailed _ ->
            ( model, Cmd.none )


{-| The save a script asked for (`Game.save()`), taken once the game may
be saved (`Engine.Game.canSave`) and written to the browser's storage
under this game's folder (`writeSave`), with a console warning for each
value it can't keep. Checked after every message, so a save asked for in
the middle of a sequence is taken as soon as it ends.
-}
takeCheckpoint : PlayingModel -> ( PlayingModel, Cmd Msg )
takeCheckpoint model =
    if (game model).saveRequested && Game.canSave model.world then
        let
            asked =
                Zak.updateGame (\g -> { g | saveRequested = False }) model.world

            ( saveGame, warnings ) =
                SaveGame.capture (game model).lastFrameTime asked
        in
        ( List.foldl (\warning -> logMessage LogWarning ("Saving the game: " ++ warning)) { model | world = asked } warnings
        , writeSave { game = Manifest.baseFolder, json = SaveGame.encode saveGame }
        )

    else
        ( model, Cmd.none )


{-| The player's options as the game has them, written to the browser's
storage under this game's folder (`writeOptions`), for the next session.
-}
storeOptions : PlayingModel -> Cmd Msg
storeOptions model =
    writeOptions { game = Manifest.baseFolder, json = Options.encode (Game.options (game model)) }


{-| Moves what the scripts logged, a script's error included
(`Engine.Callback`), from the world into `consoleLogs`, in order. Run after
every message, so `withConsoleLogs` shows it.
-}
drainZakLogs : PlayingModel -> PlayingModel
drainZakLogs model =
    let
        ( effects, drained ) =
            Zak.takeEffects model.world

        logs =
            List.filterMap
                (\effect ->
                    case effect of
                        Zak.Log level message ->
                            Just ( level, message )

                        Zak.Effect _ _ ->
                            Nothing
                )
                effects
    in
    { model | world = drained, consoleLogs = model.consoleLogs ++ logs }


{-| `model` without what belonged to the old scene if the player is in
another scene than in `previous`: the hover text, whatever was under the
mouse, and the inspector's selected actor. A script changes scene
(`Scene.enter_from`), on a click or a frame alike.
-}
dropOnSceneChange : PlayingModel -> PlayingModel -> PlayingModel
dropOnSceneChange previous model =
    if (Zipper.current (game model).scenes).id /= (Zipper.current (game previous).scenes).id then
        { model | hoverText = Nothing, selectedActor = Nothing }

    else
        model


{-| The game's one log drain: after every `update`, whatever is waiting in
`consoleLogs` (a script's own `Debug.log*`, plus the engine's own
`logError`s) goes to the browser console, and the buffer is emptied.
Draining here, once, rather than next to each of the many places a line
can be added (clicks, ticks, callbacks, ...), means a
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

  - while loading, the short sounds (`Sound.preloaded`); the boot waits
    for them (`soundsSettled`);
  - while playing, the files of the sounds playing: a big one loads the
    first time it's played, and joins in where it would be by then.

-}
withSoundLoads : ( Model, Cmd Msg ) -> ( Model, Cmd Msg, Audio.AudioCmd Msg )
withSoundLoads ( model, cmd ) =
    case model of
        Loading loading ->
            let
                ( sounds, audioCmd ) =
                    requestSounds (Sound.preloaded soundLengths) loading.soundAssets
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
                |> List.filter (\file -> not (Dict.member file sounds))
                |> List.unique
    in
    ( List.foldl (\file -> Dict.insert file Assets.Loading) sounds new
    , new
        |> List.map (\file -> Audio.loadAudio (SoundReceived file) (soundUrl file))
        |> Audio.cmdBatch
    )


{-| A sound's URL: its MP3, under the game's `Sounds/`.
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
`Debug.log*` lines reach (`drainZakLogs`), so it reaches the console
through `withConsoleLogs`, in order with the script's own output.
-}
logMessage : LogLevel -> String -> PlayingModel -> PlayingModel
logMessage level message model =
    { model | consoleLogs = model.consoleLogs ++ [ ( level, message ) ] }


logError : String -> PlayingModel -> PlayingModel
logError =
    logMessage LogError


{-| Sets `hoverText` -- the text under the mouse ("Look at hot dog",
"Enter Diner"), drawn at `position` (screen pixels) -- by asking the
game's `Input.on_hover(object)`, for the hovered object's Zak table (a
scene object's, an actor's or an inventory item's alike). A string answer
is shown; anything else (`nil`) shows nothing, as does nothing hovered at
all, or a game with no `Input.on_hover`.

Asked again on every mouse move, where DeloresDev builds the text once on
entering an object and only moves it after: same text, simpler state.

Read-only by construction, as every query is (`Callback.query`): a
`Debug.log` inside hover code still reaches the console, and nothing else
it does is kept. An error is logged on _every_ mouse move, deliberately not
deduplicated -- a broken `Input.on_hover` is a bug to fix, not a
state to live with quietly.

-}
createHoverText : Maybe Value -> Vec2 -> PlayingModel -> PlayingModel
createHoverText hovered position model =
    case hovered of
        Nothing ->
            { model | hoverText = Nothing }

        Just table ->
            case Callback.query stringAnswer (Callback.Input "on_hover") [ table ] model.world of
                ( Just text, world ) ->
                    { model | world = world, hoverText = Just { text = text, position = position, target = hoverTarget world table text } }

                ( Nothing, world ) ->
                    { model | world = world, hoverText = Nothing }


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
comes from the scripts' own counter (`Sound.nextHandle`).
-}
playInterfaceSound : String -> PlayingModel -> PlayingModel
playInterfaceSound sound model =
    let
        ( handle, sounds ) =
            Sound.nextHandle (game model).sounds
    in
    playSound (game model).lastFrameTime
        { handle = handle, sound = sound, group = Sound.Effects, loop = False, fadeIn = 0, global = False, attachedTo = Nothing }
        (updateGame (\g -> { g | sounds = sounds }) model)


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


{-| A query's answer as a string (`Callback.query`): the hover text, a
drag's label. Anything else, `nil` included, is no answer.
-}
stringAnswer : Value -> World Game -> Maybe String
stringAnswer value _ =
    case value of
        String string ->
            Just string

        _ ->
            Nothing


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
            toScenePoint event.offsetPos (sceneScalingFor (sceneAssetsFor scene model)) (game model).camera
    in
    Game.findActorUnderCursor scenePoint (game model)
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


{-| What dropping `item` on `target` would do, as the game's
`Inventory.on_drag(item, target)` says it ("Give the dime to Dave"), or
`Nothing` when the drop would do nothing. Read-only, like the hover text:
only the logs it queued are kept. A game with no `Inventory` has no
inventory to drag from, so nothing to say.
-}
dragLabel : Value -> Value -> PlayingModel -> ( Maybe String, PlayingModel )
dragLabel item target model =
    Callback.query stringAnswer (Callback.Inventory "on_drag") [ item, target ] model.world
        |> Tuple.mapSecond (\world -> { model | world = world })


{-| The hover text while `item` is dragged over `target`: what a drop would
do ("Take photo of Dave"), or none. Asked again on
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


{-| Drops `item` on `target`: the game's `Inventory.on_drop(item, target)`
runs as the selected actor's new action, when `Inventory.on_drag` said
the drop does something; otherwise nothing, and the current action
carries on.
-}
dropItem : Value -> Maybe Value -> PlayingModel -> PlayingModel
dropItem item target model =
    case target of
        Just table ->
            let
                ( label, queried ) =
                    dragLabel item table model
            in
            if label /= Nothing then
                let
                    dropped =
                        cancelAction queried
                in
                runCallback (selectedAction dropped) (Callback.Inventory "on_drop") [ item, table ] dropped

            else
                queried

        Nothing ->
            model


{-| A left click on `table`, a scene object, an actor or an inventory
item: the game's `Input.on_click(table)` runs as the selected actor's new
action.
-}
leftClick : Value -> PlayingModel -> PlayingModel
leftClick table model =
    let
        clicked =
            cancelAction model
    in
    runCallback (selectedAction clicked) (Callback.Input "on_click") [ table ] clicked


{-| The `"Inventory"` sprite sheet and texture (DeloresDev's own,
`delores/SpriteSheets/Inventory.*`), if the game has them.
-}
inventoryAssets : PlayingModel -> Maybe ( SpriteSheet, Texture.Texture )
inventoryAssets model =
    Maybe.map2 Tuple.pair (Dict.get "Inventory" model.spriteSheets) (Dict.get "Inventory" model.textures)


{-| The selected actor's Zak table, once `Actor.select` has run.
-}
currentActorValue : PlayingModel -> Maybe Value
currentActorValue model =
    (game model).currentActorId
        |> Maybe.andThen (\id -> Actor.get id (game model).actors)
        |> Maybe.andThen .zakBehavior


{-| Re-reads what the current actor carries -- the game's
`Inventory.items(actor)` (`shared/Inventory.zak`), asked once per
frame (read-only, like hover text) -- and lays it out on screen
(`Engine.Ui.Inventory.layout`). Asking every frame, instead of
DeloresDev's own hand-called `refreshInventory()`, means a pickup, a
removal or an item's icon changing can't leave the row stale. A game
without an `Inventory` global has no row, and no error; any other
failure is logged every frame, deliberately (see `createHoverText`).
-}
refreshInventory : PlayingModel -> PlayingModel
refreshInventory model =
    case ( inventoryAssets model, currentActorValue model, inventoryShown model ) of
        ( Just ( sheet, _ ), Just actorValue, True ) ->
            case Callback.query inventoryEntries (Callback.Inventory "items") [ actorValue ] model.world of
                ( Just entries, world ) ->
                    { model | world = world, inventory = Inventory.layout Settings.screenWidth Settings.screenHeight sheet entries }

                ( Nothing, world ) ->
                    { model | world = world, inventory = [] }

        -- Nothing to show: the sheet hasn't loaded, nobody is selected
        -- (`Actor.select`), so there's no actor to ask about, or the
        -- input or a close-up hides it (`inventoryShown`).
        _ ->
            { model | inventory = [] }


{-| The items `Inventory.items` answers, each an `{ item, icon }` table;
an answer that isn't an array has none.
-}
inventoryEntries : Value -> World Game -> Maybe (List { item : Value, icon : String })
inventoryEntries value world =
    let
        entry table =
            case ( Zak.getField "item" table world, Zak.getField "icon" table world ) of
                ( Just item, Just (String icon) ) ->
                    Just { item = item, icon = icon }

                _ ->
                    Nothing
    in
    Just (Zak.items value world |> Maybe.withDefault [] |> List.filterMap entry)


{-| Whether the inventory row shows. A close-up on screen
(`Scene.isCloseUp`) hides it, as DeloresDev's `startCloseup` does
(`hideInventory`). Otherwise it depends on the input
(`Engine.Game.Input`): a conversation hides it, as DeloresDev's
`_startYack` does, and so does a cutscene, as TWP hides its HUD; a
`Thread.with_input_off` block leaves it on screen, though clicks on it do
nothing.
-}
inventoryShown : PlayingModel -> Bool
inventoryShown model =
    if (Zipper.current (game model).scenes).isCloseUp then
        False

    else
        case Game.input model.world of
            InputOn ->
                True

            Yacking ->
                False

            Cutscene _ ->
                False

            InputOff ->
                True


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

        YackReceived key (Ok text) ->
            tryStartPlaying Nothing { loading | loaded = loading.loaded + 1, yacks = Dict.insert key (Assets.Loaded text) loading.yacks }

        YackReceived key (Err _) ->
            ( BootFailed ("Oops! Error while loading yack " ++ key), Cmd.none )

        -- Sounds never fail the boot: a failure is logged and stays
        -- silent (`SoundAssets`).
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


{-| The first `Failed` message across every one of `loading`'s six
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
    , failureIn loading.yacks
    ]
        |> List.filterMap identity
        |> List.head


{-| Records an MP3's arrival, and a warning for the console if it failed.
-}
receiveSound : String -> Result Audio.LoadError Audio.Source -> SoundAssets -> ( SoundAssets, Maybe String )
receiveSound file result sounds =
    case result of
        Ok source ->
            ( Dict.insert file (Assets.Loaded source) sounds, Nothing )

        Err error ->
            let
                message =
                    "Couldn't load sound " ++ file ++ " (" ++ audioLoadErrorToString error ++ "): it stays silent"
            in
            ( Dict.insert file (Assets.Failed message) sounds, Just message )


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


{-| Whether the boot can stop waiting for sounds: every short one
(`Sound.preloaded`) has loaded or failed. The longer ones load on first
play.
-}
soundsSettled : SoundAssets -> Bool
soundsSettled sounds =
    Sound.preloaded soundLengths
        |> List.all
            (\file ->
                case Dict.get file sounds of
                    Just (Assets.Loaded _) ->
                        True

                    Just (Assets.Failed _) ->
                        True

                    _ ->
                        False
            )


{-| Checked after every `*Received` message -- only actually starts the
game once every one of `Manifest`'s files has landed `Loaded` in all
five `loading` dicts (and the small sounds have settled); otherwise just
keeps waiting, whichever ones arrived first. Once they have, it asks for
the time (`ReadyToPlay`) and starts with it: the game's clock
(`lastFrameTime`) begins there, so a sound the boot scripts start gets a
real start time, not the epoch, and it seeds Zak's and the sounds'
random generators. Unlike the old staged `Loading -> Booting -> Playing`
flow, there's no second wait once this succeeds: every costume/texture
`Actor.place` could ever need is already real by the time boot's Zak
`boot()` runs, so `startPlaying` applies its `changes` immediately.
-}
tryStartPlaying : Maybe Posix -> LoadingModel -> ( Model, Cmd Msg )
tryStartPlaying startTime loading =
    case firstFailure loading of
        Just message ->
            ( BootFailed message, Cmd.none )

        Nothing ->
            case ( Assets.allLoadedDict loading.sources, Assets.allLoadedDict loading.scenes, Assets.allLoadedDict loading.spriteSheetData ) of
                ( Just sourceTexts, Just scenes, Just spriteSheetData ) ->
                    case ( Assets.allLoadedDict loading.textures, Assets.allLoadedDict loading.costumes, Assets.allLoadedDict loading.yacks ) of
                        ( Just textures, Just costumes, Just yackTexts ) ->
                            case ( startTime, soundsSettled loading.soundAssets ) of
                                ( _, False ) ->
                                    ( Loading loading, Cmd.none )

                                ( Just time, True ) ->
                                    startPlaying time loading { sourceTexts = sourceTexts, yackTexts = yackTexts } scenes spriteSheetData textures costumes

                                ( Nothing, True ) ->
                                    ( Loading loading, Task.perform ReadyToPlay Time.now )

                        _ ->
                            ( Loading loading, Cmd.none )

                _ ->
                    ( Loading loading, Cmd.none )


{-| Runs Zak's boot chain and applies its resulting `changes` -- the
whole reason this can happen in one step, unlike the old
`tryStartPlaying`/`finishBooting` split, is that every costume/texture
`Actor.place`'s anchor math could need is already `Loaded` in `scenes`/
`spriteSheetData`/`textures`/`costumes` by the time this runs: nothing
is ever placed against a costume size of `vec2 0 0` and corrected later.
-}
startPlaying : Posix -> LoadingModel -> { sourceTexts : Dict String String, yackTexts : Dict String String } -> Dict String Scene -> Dict String SpriteSheet -> Dict String Texture.Texture -> Dict String Costume -> ( Model, Cmd Msg )
startPlaying time loading { sourceTexts, yackTexts } loadedScenes spriteSheetData textures costumes =
    let
        -- Scenes get their engine ids here: from `Scene.firstId`, in
        -- name order (their own namespace, apart from actors).
        scenes =
            loadedScenes
                |> Dict.toList
                |> List.indexedMap (\index ( name, scene ) -> ( name, { scene | id = Scene.firstId + index } ))
                |> Dict.fromList

        modelWithActors =
            initPlaying scenes spriteSheetData textures costumes sourceTexts (Dict.keys yackTexts)
                |> (\model ->
                        { model
                            | soundAssets = loading.soundAssets
                            , world =
                                reseedWorld (Time.posixToMillis time) model.world
                                    |> Zak.updateGame
                                        (\g ->
                                            { g
                                                | sounds = Sound.init
                                                , soundLengths = soundLengths
                                                , lastFrameTime = time
                                            }
                                                |> Game.applyOptions loading.storedOptions
                                        )
                        }
                   )

        -- The yacks first, so `new_game()` could already start one.
        -- `boot()` defines everything, then the stored save is loaded, or
        -- `new_game()` starts the game.
        afterBoot =
            case
                Boot.compileYacks yackTexts modelWithActors.world
                    |> Result.andThen (\( yacks, compiled ) -> Boot.run sourceTexts (Zak.updateGame (\g -> { g | conversations = Conversation.init yacks }) compiled))
                    |> Result.andThen (loadOrStart loading.storedSave)
            of
                Ok ( startedWorld, warnings ) ->
                    let
                        -- An object on a layer its scene doesn't have is
                        -- drawn on the background instead.
                        layerWarnings =
                            List.concatMap Scene.objectLayerWarnings (Zipper.toList (Zak.game startedWorld).scenes)
                    in
                    List.foldl (logMessage LogWarning) (drainZakLogs { modelWithActors | world = startedWorld }) (warnings ++ layerWarnings)

                Err error ->
                    -- As if Engine.Boot's sources had defined nothing -- every
                    -- actor/scene just keeps using `Actor.elmDispatch`'s generic
                    -- fallback replies, same as before this module existed.
                    -- Logged, not silent: a broken .zak file used to fail with
                    -- zero diagnostic signal anywhere. `Zak.errorToString`
                    -- needs the failing source's own text for its line snippet --
                    -- `Boot.bootFile` is the one file `Boot.run` actually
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

                                Boot.YackErrors name errors ->
                                    "Yacks/"
                                        ++ name
                                        ++ ".yack:\n\n"
                                        ++ String.join "\n\n" (List.map (Compiler.errorToString (Dict.get name yackTexts |> Maybe.withDefault "")) errors)
                    in
                    logError ("Zak boot error (a .zak source failed to parse/run; continuing as if it defined nothing): " ++ message) modelWithActors

        -- Placing the starting actor into the starting scene is
        -- real content too -- `Boot.zak`'s own `new_game()` enters the
        -- first scene (the opening's, or a debug scenario's) like any
        -- other scene change, before `Boot.newGame` returns. Nothing left
        -- to synthesize here -- `afterBoot` already reflects it. Only the "did boot even
        -- select someone" warning survives, unrelated to placement
        -- itself: a broken boot script can still skip `Actor.select`
        -- (in which case `Scene.enter_from` would have failed loudly
        -- too, as nobody is selected -- this is a defense-in-depth
        -- check, not the only signal).
        newModel =
            case (game afterBoot).currentActorId of
                Just _ ->
                    afterBoot

                Nothing ->
                    logMessage LogWarning "Zak boot warning: new_game() never called Actor.select -- no actor is placed in the starting scene" afterBoot
    in
    -- Boot has to enter a scene: the scripts alone decide where the game
    -- starts. What it logged (a script error, say) still reaches the
    -- console.
    if Scene.isVoid (Zipper.current (game newModel).scenes) then
        ( BootFailed "Oops! Boot.zak's new_game() never entered a scene (Scene.enter_from or Scene.show). See the console."
        , logToConsole (List.map consoleEntry newModel.consoleLogs)
        )

    else
        ( Playing newModel, Cmd.none )


{-| `storedSave` loaded over `booted`, which `Boot.run` just booted, or a
new game (`Boot.newGame`) when there's none, or it can't be: it doesn't
read (another format, say), or its scene is one the game no longer has.
Also gives back a warning for each thing the load skipped, and for a save
it gave up on.
-}
loadOrStart : Maybe String -> World Game -> Result Boot.BootError ( World Game, List String )
loadOrStart storedSave booted =
    let
        newGame warnings =
            Boot.newGame booted |> Result.map (\started -> ( started, warnings ))
    in
    case Maybe.map SaveGame.decode storedSave of
        Nothing ->
            newGame []

        Just (Err why) ->
            newGame [ "The saved game can't be read, so a new game starts: " ++ why ]

        Just (Ok saveGame) ->
            let
                ( loaded, skipped ) =
                    SaveGame.load saveGame booted

                warnings =
                    List.map (\warning -> "Loading the saved game: " ++ warning) skipped
            in
            if Scene.isVoid (Zipper.current (Zak.game loaded).scenes) then
                newGame (warnings ++ [ "The saved game's scene can't be entered, so a new game starts" ])

            else
                Ok ( loaded, warnings )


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
                -- the boot's real time: it froze the blinds fx fully
                -- "closed" forever, since its own 0.4s duration is
                -- instantly blown through in one huge step -- see
                -- SceneFx.update -- and sent every dt-driven actor update
                -- just as far out).
                dt =
                    min (1 / 15) (toFloat (Time.posixToMillis time - Time.posixToMillis (game model).lastFrameTime) / 1000)

                scene =
                    Zipper.current (game model).scenes

                -- By id, each read from the game when its turn comes: an
                -- earlier actor's `Game.on_actor_arrived` can change it.
                actorIds =
                    Actor.actorsInScene (Just scene.id) (game model).actors
                        |> List.map .id

                advance id accum =
                    case Actor.get id (game accum).actors of
                        Just a ->
                            advanceActor a accum

                        Nothing ->
                            accum

                advanceActor a accum =
                    let
                        ( arrived, updatedActor ) =
                            Actor.update dt a

                        -- Keeps a character's `zOrder` genuinely
                        -- position-driven, refreshed every frame
                        -- right alongside its own position -- an
                        -- object's is static, set once at promotion,
                        -- and never touched here. See
                        -- `Engine.Actor.actorZOrder`'s own doc for
                        -- the numeric scheme.
                        newActor =
                            if Actor.isCharacter updatedActor then
                                let
                                    y =
                                        (Actor.absAnchor updatedActor).y
                                in
                                Actor.setZOrder (Actor.actorZOrder scene.size.y y) updatedActor

                            else
                                updatedActor

                        accumWithActor =
                            updateGame (\g -> { g | actors = Dict.insert a.id newActor g.actors }) accum
                    in
                    case ( arrived, newActor.zakBehavior ) of
                        ( True, Just targetValue ) ->
                            -- A `Walking` motor just completed: the game's
                            -- `Game.on_actor_arrived`, on every arrival,
                            -- as real `_actorArrived`. Delores's decides
                            -- whether a verb deferred by `exec_sentence`
                            -- (`self._exec`) is waiting.
                            runCallback (Actor.actionThreadsOwner a.id) (Callback.Game "on_actor_arrived") [ targetValue ] accumWithActor

                        _ ->
                            accumWithActor

                newModel =
                    List.foldl advance
                        -- The frame's time first, so what a native starts
                        -- during the frame starts now.
                        (updateGame (\g -> { g | gameTime = g.gameTime + dt, lastFrameTime = time }) model)
                        actorIds
                        |> updateGame (SceneFx.update dt)
                        |> (\moved -> { moved | world = Game.runTriggers moved.world })
                        |> fireAnimationTriggers (game model).lastFrameTime time (game model).actors
                        |> settleAnimations time
                        |> updateGame (Camera.update dt)
                        -- Before the threads run, so `Cutscene.run`'s
                        -- caller carries on the frame the cutscene ends.
                        |> (\settling -> { settling | world = Cutscene.settle Game.cutsceneHost settling.world })
                        |> tickZak dt
                        |> (\ticked -> { ticked | world = Conversation.update Game.conversationHost dt ticked.world })
                        |> dropInteractionsWhileLocked
                        |> refreshInventory
            in
            let
                -- A sound that ended (or was stopped) this frame reads as
                -- stopped to scripts from the next (`Sound.is_playing`).
                sounds =
                    Sound.prune time (game newModel).sounds
            in
            ( { newModel | world = Zak.updateGame (\g -> { g | sounds = sounds }) newModel.world }
            , Cmd.none
            )

        MouseMoved event ->
            if isInputOff model then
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

                    ( Nothing, Just _ ) ->
                        -- The hover text stays hidden until the pop-up
                        -- closes; the pop-up highlights its own rows.
                        ( moved, Cmd.none )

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

        DebugActorSelected id ->
            ( { model | selectedActor = Just id, inspectorTab = Inspector.ObjectTab }, Cmd.none )

        InspectorTabPicked tab focusTab ->
            ( { model | inspectorTab = tab }, Task.attempt InspectorTabFocused focusTab )

        InspectorTabFocused _ ->
            ( model, Cmd.none )

        OptionsOpened ->
            ( { model | optionsOpen = True }, showModal OptionsDialog.dialogId )

        OptionsButtonPressed button ->
            -- The main button only, as the back button; any other press
            -- stops at the button.
            if button == 0 then
                ( { model | optionsOpen = True }, showModal OptionsDialog.dialogId )

            else
                ( model, Cmd.none )

        OptionsClosed ->
            ( { model | optionsOpen = False }, storeOptions model )

        OptionsChanged optionsMsg ->
            ( updateGame (\g -> Game.applyOptions (OptionsDialog.update optionsMsg (Game.options g)) g) model, Cmd.none )

        RestartChosen ->
            -- The options first: the page reloads right after.
            ( model, Cmd.batch [ storeOptions model, restartGame Manifest.baseFolder ] )

        ChoicePicked slot ->
            ( { model | world = Conversation.choose Game.conversationHost slot model.world }, Cmd.none )

        VerbChosen verb ->
            case model.verbMenu of
                Just menu ->
                    if isInputOff model then
                        ( model, Cmd.none )

                    else
                        let
                            chosen =
                                cancelAction { model | verbMenu = Nothing }
                        in
                        ( runCallback (selectedAction chosen) (Callback.Input "on_verb_chosen") [ menu.target, String verb ] chosen
                        , Cmd.none
                        )

                Nothing ->
                    -- A Mac's Ctrl-click can send a row's click after its
                    -- `contextmenu` has chosen it.
                    ( model, Cmd.none )

        VerbRowPressed ->
            ( model, Cmd.none )

        EscapePressed ->
            case Game.input model.world of
                Cutscene _ ->
                    ( { model | world = Cutscene.skipByPlayer Game.cutsceneHost model.world }, Cmd.none )

                _ ->
                    ( { model | world = Game.leaveCloseUp model.world }, Cmd.none )

        BackButtonPressed button ->
            -- The main button only, as ESC does; any other press stops
            -- at the button.
            if button == 0 then
                ( { model | world = Game.leaveCloseUp model.world }, Cmd.none )

            else
                ( model, Cmd.none )

        LinesSkipped ->
            ( { model | world = Zak.updateGame Game.skipLines model.world }, Cmd.none )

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
            if event.button /= MainButton || event.keys.ctrl || isInputOff model then
                -- The right button goes through `contextmenu`
                -- (`MouseRightClicked`), and so does a Mac's Ctrl-click:
                -- its press is the left button's, with Ctrl held.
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
                                    updateGame (\g -> { g | actors = updateActor actorId (Actor.setFastWalking True) g.actors }) model

                                Nothing ->
                                    model
                            , Cmd.none
                            )

                        else
                            pressed False event model

                    _ ->
                        -- Anything else acts on the press, as DeloresDev's
                        -- `_clickedDownAt`: the pop-up's rows, a scene
                        -- object, the floor.
                        pressed False event model

        MouseReleased event ->
            let
                released =
                    { model | drag = Drag.none }
            in
            if event.button /= MainButton then
                ( model, Cmd.none )

            else if isInputOff model then
                ( released, Cmd.none )

            else
                case Drag.release model.drag of
                    Drag.Clicked slot ->
                        -- An item pressed and let go: a left click on it.
                        ( leftClick slot.item released, Cmd.none )

                    Drag.Dropped slot _ ->
                        ( dropItem slot.item (dropTarget slot event released) { released | hoverText = Nothing }, Cmd.none )

                    Drag.NoRelease ->
                        ( released, Cmd.none )

        MouseRightClicked event ->
            -- Whatever its button: a Mac's Ctrl-click is the left one.
            pressed True event model

        _ ->
            ( model, Cmd.none )


{-| A press that acts at once: a right click (`secondary`, the browser's
`contextmenu`) anywhere, or a left one anywhere but on an inventory item.
While the verb pop-up is open, a press only closes it, as real
`_clickedDownAt` returns `HANDLED` once it has closed it; a press on one of
its rows never gets here (`VerbChosen`). Otherwise it's an item, a scene
object or the floor (`clickedOutsideMenu`).
-}
pressed : Bool -> Event -> PlayingModel -> ( PlayingModel, Cmd Msg )
pressed secondary event model =
    if isInputOff model then
        -- A conversation, a cutscene or a `Thread.with_input_off` block
        -- is running (`isInputOff`).
        ( model, Cmd.none )

    else
        case model.verbMenu of
            Just _ ->
                ( { model | verbMenu = Nothing }, Cmd.none )

            Nothing ->
                clickedOutsideMenu secondary event model


{-| A press with no verb pop-up open: a right click on an item, or either
button on a scene object or the floor. A right click on an item or an
object opens the pop-up (`openVerbMenu`), a left one hands it to
`Input.on_click`. A left press on an item waits for the release
instead (`MousePressed`).
-}
clickedOutsideMenu : Bool -> Event -> PlayingModel -> ( PlayingModel, Cmd Msg )
clickedOutsideMenu rightClick event model =
    let
        scene =
            Zipper.current (game model).scenes

        scenePoint =
            toScenePoint event.offsetPos (sceneScalingFor (sceneAssetsFor scene model)) (game model).camera

        clickTable table =
            if rightClick then
                ( openVerbMenu table (screenPoint event) model, Cmd.none )

            else
                ( leftClick table model, Cmd.none )
    in
    case Inventory.hitTest (screenPoint event) model.inventory of
        Just slot ->
            -- An inventory item: a left click's verb runs right away,
            -- no walking (real `execSentence`'s inventory branch).
            clickTable slot.item

        Nothing ->
            case Game.findActorUnderCursor scenePoint (game model) of
                Just target ->
                    case target.zakBehavior of
                        Just table ->
                            clickTable table

                        Nothing ->
                            -- An actor with no Zak table. Every scene
                            -- object gets one (`define_scene`), so
                            -- only a scene no script defined leaves
                            -- one here: no verbs, so a click does
                            -- nothing, as on an object with no
                            -- default verb in DeloresDev.
                            ( model, Cmd.none )

                Nothing ->
                    -- Clicked on the floor: a walk, which cancels
                    -- the current action.
                    ( cancelAction (walkHero scenePoint model), Cmd.none )


{-| The selected actor walks to `point` on the floor, through the
walkboxes of its scene (`Game.walkRegionsFor`), unless it's already there.
Nobody selected yet, nobody walks.
-}
walkHero : Vec2 -> PlayingModel -> PlayingModel
walkHero point model =
    case (game model).currentActorId |> Maybe.andThen (\id -> Actor.get id (game model).actors) of
        Just hero ->
            if Actor.isCloseTo point hero then
                model

            else
                updateGame (Game.updateActor hero.id (Actor.walkTo (Actor.walkSpeed model.world hero) (Game.walkRegionsFor (game model) hero) point Nothing)) model

        Nothing ->
            model


{-| Opens the verb pop-up for `table` (a scene object's or an inventory
item's Zak table), right-clicked at `clickPoint` (screen pixels): asks
the game's `Input.verb_menu` for the rows (read-only, like the hover
text), with its beep (`verbMenuSound`). No rows, or no
`Input.verb_menu`, opens nothing. The hover text is cleared, as real `openVerbsFor` deletes
it.
-}
openVerbMenu : Value -> Vec2 -> PlayingModel -> PlayingModel
openVerbMenu table clickPoint model =
    case Callback.query verbMenuRows (Callback.Input "verb_menu") [ table ] model.world of
        ( Just rows, world ) ->
            case VerbMenu.open table rows clickPoint of
                Just menu ->
                    { model | world = world, verbMenu = Just menu, hoverText = Nothing }
                        |> playInterfaceSound verbMenuSound

                Nothing ->
                    { model | world = world, verbMenu = Nothing, hoverText = Nothing }

        ( Nothing, world ) ->
            { model | world = world }


{-| The rows `Input.verb_menu` answers, each a `{ verb, label }` table; an
answer that isn't an array has none.
-}
verbMenuRows : Value -> World Game -> Maybe (List { verb : String, label : String })
verbMenuRows value world =
    let
        row table =
            case ( Zak.getField "verb" table world, Zak.getField "label" table world ) of
                ( Just (String verb), Just (String label) ) ->
                    Just { verb = verb, label = label }

                _ ->
                    Nothing
    in
    Just (Zak.items value world |> Maybe.withDefault [] |> List.filterMap row)


{-| Calls the game's `Game.on_animation_triggered(actor, name)` for every
animation frame trigger an actor in the current scene reaches between the
frame at `before` and this one at `now` (`Actor.triggersReached`),
DeloresDev's `_triggerSound` callback: footsteps and other sounds timed
to a frame. `previousActors` are the actors as they were at `before`, to
tell an animation that just replaced another.

Runs before `settleAnimations`, so a trigger on a non-looping
animation's last frame still fires. What the scripts ask for is applied
next frame, as for a trigger's `trigger_enter`.

-}
fireAnimationTriggers : Posix -> Posix -> Dict ActorId Actor -> PlayingModel -> PlayingModel
fireAnimationTriggers before now previousActors model =
    let
        scene =
            Zipper.current (game model).scenes

        fire actor accum =
            case actor.zakBehavior of
                Just actorValue ->
                    Actor.triggersReached before now (Dict.get actor.id previousActors |> Maybe.andThen Actor.animation) actor
                        |> List.foldl
                            (\name -> runCallback (Scene.sceneThreadsOwner scene.id) (Callback.Game "on_animation_triggered") [ actorValue, String name ])
                            accum

                Nothing ->
                    accum
    in
    List.foldl fire model (Actor.actorsInScene (Just scene.id) (game model).actors)


{-| Settles every actor's finished animation (`Actor.settleIfFinished`),
in any scene. Runs after the motors and the triggers, so an animation a
script just started is already there, and before `tickZak`, so the
scripts see it end (`Actor.is_animating`, `Thread.wait_while_animating`)
on the frame it does. An actor in no scene is left as it is.
-}
settleAnimations : Posix -> PlayingModel -> PlayingModel
settleAnimations time model =
    let
        settle _ actor =
            if actor.sceneId == Nothing then
                actor

            else
                Actor.settleIfFinished time actor
    in
    updateGame (\g -> { g | actors = Dict.map settle g.actors }) model


{-| Advances every waiting Zak thread by one scheduler step. A thread
resuming here reads the game as this frame left it: `tickZak` runs last
in the per-frame pipe, after the motors and the arrival dispatch.

Per-thread runtime errors from a bad resume (the thread itself is
dropped by `Zak.tick`) go to the browser console, via
`logError`/`withConsoleLogs`.

-}
tickZak : Float -> PlayingModel -> PlayingModel
tickZak dt model =
    let
        ( threadErrors, ticked ) =
            Zak.tick dt model.world
    in
    -- `tick` gives the errors back in the order the threads failed.
    List.foldl (threadErrorMessage >> logError) { model | world = ticked } threadErrors


{-| Starts an interface sound (`playInterfaceSound`). One that can't start
(a sound the game doesn't have) is logged.
-}
playSound : Posix -> Sound.Request -> PlayingModel -> PlayingModel
playSound now request model =
    case Sound.play (game model).soundLengths request now (game model).sounds of
        Ok sounds ->
            updateGame (\g -> { g | sounds = sounds }) model

        Err message ->
            logMessage LogWarning message model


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
            let
                total =
                    loadingTotal loading
            in
            page
                [ H.div [ A.class "loading" ]
                    [ H.text ("Loading " ++ String.fromInt loading.loaded ++ " / " ++ String.fromInt total)
                    , loadingBar loading.loaded total
                    ]
                ]

        BootFailed message ->
            page
                [ H.div [ A.class "loading loading--error" ] [ H.text message ]
                ]


{-| The page, whatever the game is doing: the game's own font stylesheet
(`Manifest.fontStylesheet`), if it has one, then `children`. The link is
the first child of every page, so it stays put from the loading screen
on, and the browser fetches the stylesheet once.
-}
page : List (Html msg) -> Html msg
page children =
    case Manifest.fontStylesheet of
        Just href ->
            H.main_ [] (H.node "link" [ A.rel "stylesheet", A.href href ] [] :: children)

        Nothing ->
            H.main_ [] children


{-| The bar under the loading text: filled to `loaded` out of `total`.
-}
loadingBar : Int -> Int -> Html msg
loadingBar loaded total =
    let
        percent =
            100 * toFloat loaded / toFloat (max 1 total) |> min 100
    in
    H.div [ A.class "loading__bar" ]
        [ H.div [ A.class "loading__fill", A.style "width" (String.fromFloat percent ++ "%") ] [] ]


{-| Every file the loading screen waits for: `Manifest`'s, plus the
short sounds.
-}
loadingTotal : LoadingModel -> Int
loadingTotal _ =
    Manifest.totalFiles + List.length (Sound.preloaded soundLengths)


playingView : PlayingModel -> Html Msg
playingView model =
    page
        [ H.div [ A.class "scene" ]
            [ sceneView model
            ]
        , OptionsDialog.view { toMsg = OptionsChanged, closed = OptionsClosed, restart = RestartChosen } (Game.options (game model))
        , viewInspector model
        ]


{-| The debug inspector, with the debug overlay: the selected actor, if
it's in the current scene, and the scene, once it's not `Scene.void`.
-}
viewInspector : PlayingModel -> Html Msg
viewInspector model =
    if model.showDebugOverlay then
        let
            scene =
                Zipper.current (game model).scenes
        in
        Inspector.view
            { tab = model.inspectorTab
            , pickTab = InspectorTabPicked
            , selected =
                model.selectedActor
                    |> Maybe.andThen (\id -> Game.findActor id (game model))
                    |> Maybe.andThen
                        (\actor ->
                            if actor.sceneId == Just scene.id then
                                Just { actor = actor, handlers = Actor.inspectHandlers model.world actor }

                            else
                                Nothing
                        )
            , scene =
                if Scene.isVoid scene then
                    Nothing

                else
                    Just scene
            , camera = (game model).camera
            }

    else
        H.text ""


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


{-| An actor's own entities for this frame -- finds the sheet its costume
cuts its frames from (`sheetAssetsFor`), then delegates the actual
entity-building to `Engine.Actor.toEntity`, the same "resolve which
assets apply here, build entities in `Engine.*`" split `Engine.Scene`'s
own old `frameEntity`/`objectEntity` already established. `[]` for a
costume whose sheet the game doesn't have, such as an empty one. Called
once per actor in the current scene (`sceneView`), character and object
alike.

Also resolves the real, scene-driven render scale here -- `Engine.Scene.
scaleAt`, fed `sceneAssets.scene.scaling` (parsed via `Scene.parseScaling`
-- already normalized into this codebase's own top-down convention at
conversion time, `scripts/convert_wimpy.py`, so no `sceneHeight` needed
here anymore) and this actor's own anchor Y (`anchor.y`, below) -- not raw
`actor.position`, which differs from the anchor by a real, non-trivial
amount for the default anchor, at the feet.

`anchor` (`Actor.absAnchor actor`, the "where this actor is actually
standing" point `walkTo`/`isCloseTo`/`Scene.enter_from` already use) is passed
through to `Engine.Actor.toEntity` alongside `scale` itself, not just
used for the scale-curve lookup above -- `scale` needs to grow around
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

It's drawn with its own layer's camera offset (`Game.cameraOffsetFor`):
the stars on the sky scroll with the sky, not with the background.

-}
actorEntities : Mat4 -> PlayingModel -> SceneAssets -> Actor -> List ( Scene.DrawOrder, WebGL.Entity )
actorEntities projectionMatrix model sceneAssets actor =
    case Actor.sheet actor |> Maybe.andThen (\sheet -> sheetAssetsFor sheet model) of
        Just sheetAssets ->
            let
                anchor =
                    Actor.absAnchor actor

                scale =
                    Scene.scaleAt (Scene.parseScaling sceneAssets.scene.scaling) anchor.y

                -- One tint for the whole actor, taken at its feet, as
                -- DeloresDev does (`Engine.Lighting`); white, which leaves
                -- the art unchanged, for an actor that isn't lit.
                tint =
                    if Actor.usesLighting actor then
                        Lighting.tintAt (game model).lastFrameTime sceneAssets.scene.lighting anchor

                    else
                        Color.white
            in
            Actor.toEntity projectionMatrix (Game.cameraOffsetFor actor (game model)) tint (game model).lastFrameTime sheetAssets scale anchor actor

        Nothing ->
            []


sceneView : PlayingModel -> Html Msg
sceneView model =
    let
        scene =
            Zipper.current (game model).scenes

        -- A scene renders via one fully z-sorted WebGL canvas (`Engine
        -- .Scene.entitiesWithZOrder`, combined with Delores's own entity
        -- and `Fx`'s own entities). One whose sheet the game doesn't have
        -- draws nothing here.
        maybeSceneAssets =
            sceneAssetsFor scene model

        -- The fixed screen (`Settings.screenWidth`/`screenHeight`) in real
        -- pixels: the WebGL canvas' own backing buffer, and (see below)
        -- this wrapper's own CSS box. `width`/`height` are the camera
        -- window in scene-space pixels, at the current scene's own scale
        -- (`Camera.init`).
        scaling =
            sceneScalingFor maybeSceneAssets

        width =
            (game model).camera.width

        height =
            (game model).camera.height

        physicalWidth =
            round Settings.screenWidth

        physicalHeight =
            round Settings.screenHeight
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
                                    ++ List.concatMap (actorEntities projectionMatrix model assets) (List.filter (shownIn scene) (Actor.actorsInScene (Just scene.id) (game model).actors))
                                )
                                ++ inventoryEntities
                                ++ sortedEntities (SceneFx.entitiesWithZOrder projectionMatrix width height (game model).fx)
                    in
                    [ webglLayer physicalWidth physicalHeight entities ]

                Nothing ->
                    []
            , viewDebugBuildNote
            , viewSceneTexts model
            , viewBackButton model
            , viewOptionsButton model
            , model.hoverText |> Maybe.map (HoverText.view { width = Settings.screenWidth, height = Settings.screenHeight }) |> Maybe.map List.singleton |> Maybe.withDefault []
            , model.verbMenu |> Maybe.map (VerbMenu.view { choose = VerbChosen, ignore = VerbRowPressed }) |> Maybe.map List.singleton |> Maybe.withDefault []
            , viewSayLines model
            , viewChoiceMenu model
            , if model.showDebugOverlay then
                DebugOverlay.view
                    { scaling = scaling
                    , translation = Camera.translation (game model).camera
                    , actorTranslation = \actor -> Game.cameraOffsetFor actor (game model)
                    , select = DebugActorSelected
                    , selected = model.selectedActor
                    }
                    scene
                    (List.filter (shownIn scene) (Actor.actorsInScene (Just scene.id) (game model).actors))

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
via `game.css`, since this canvas is a descendant of the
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


{-| The texts the scene on screen draws over itself (`Scene.draw_text`),
under the hover text and the say lines.
-}
viewSceneTexts : PlayingModel -> List (Html Msg)
viewSceneTexts model =
    let
        scene =
            Zipper.current (game model).scenes
    in
    SceneText.view
        (sceneScalingFor (sceneAssetsFor scene model))
        (Camera.translation (game model).camera)
        (SceneFx.coverAmount (game model).fx)
        scene.texts


{-| A debug build says so at the top left of the screen, with the key
that toggles the inspector (`shortcutKey`). Clicks go through it.
-}
viewDebugBuildNote : List (Html Msg)
viewDebugBuildNote =
    if Settings.buildDebug then
        [ H.div
            [ A.class "debug-build-note"
            , A.style "position" "absolute"
            , A.style "top" "1rem"
            , A.style "left" "1rem"
            ]
            [ H.text "Debug build, press d key to toggle inspector" ]
        ]

    else
        []


{-| The close-ups' back button, DeloresDev's `createExitButton`
(`Helpers.dinky:19-45`), while the player can leave the close-up on screen
(`Game.canLeaveCloseUp`), with the game's art and tints
(`Settings.ui*`). At DeloresDev's
`point(SCREEN_LEFT+60, SCREEN_TOP-60)`, its y up, scaled by 3, with its
`imageWiggle(image, 0.25, 2, 1)`.
-}
viewBackButton : PlayingModel -> List (Html Msg)
viewBackButton model =
    case buttonArt Settings.uiBackButtonFrame model of
        Just art ->
            if Game.canLeaveCloseUp model.world then
                [ Button.view
                    { art = art
                    , center = vec2 60 60
                    , scale = 3
                    , color = Settings.uiBackButtonColor
                    , hoverColor = Settings.uiBackButtonHoverColor
                    , wiggle = 2
                    , press = BackButtonPressed
                    }
                ]

            else
                []

        Nothing ->
            []


{-| The options button, DeloresDev's gear (`showGearIcon`,
`Options.dinky:63-79`), with the game's art (`Settings.uiOptionsButtonFrame`):
at DeloresDev's `point(SCREEN_RIGHT-60, SCREEN_TOP-60)`, its y up,
scaled by 3, untinted, with its `imageWiggle(image, 0.25, 1, 2)`. A press
opens the options dialog, as the "o" key does. It shows while
`optionsButtonShown`.
-}
viewOptionsButton : PlayingModel -> List (Html Msg)
viewOptionsButton model =
    case buttonArt Settings.uiOptionsButtonFrame model of
        Just art ->
            if optionsButtonShown model then
                [ Button.view
                    { art = art
                    , center = vec2 (Settings.screenWidth - 60) 60
                    , scale = 3
                    , color = "#ffffff"
                    , hoverColor = "#ffffff"
                    , wiggle = 1
                    , press = OptionsButtonPressed
                    }
                ]

            else
                []

        Nothing ->
            []


{-| Whether the options button shows: not during a cutscene, as
DeloresDev's `_startCutscene` hides its gear, nor during a
`Thread.with_input_off` block. It does show in a conversation and on a
close-up.
-}
optionsButtonShown : PlayingModel -> Bool
optionsButtonShown model =
    case Game.input model.world of
        InputOn ->
            True

        Yacking ->
            True

        Cutscene _ ->
            False

        InputOff ->
            not (Game.hasInputOffThreads model.world)


{-| The art for a button (`Engine.Ui.Button`): the frame named `frame` of
the game's UI sheet (`Settings.uiSheet`), with the URL the browser loads
it from, if the game has both.
-}
buttonArt : String -> PlayingModel -> Maybe Button.Art
buttonArt frame model =
    Maybe.map2 (\url spriteSheet -> Button.art url spriteSheet frame)
        (List.find (Tuple.first >> (==) Settings.uiSheet) Manifest.textures |> Maybe.map Tuple.second)
        (Dict.get Settings.uiSheet model.spriteSheets)
        |> Maybe.andThen identity


viewSayLines : PlayingModel -> List (Html Msg)
viewSayLines model =
    SayLine.view
        { width = Settings.screenWidth, height = Settings.screenHeight }
        (sceneScalingFor (sceneAssetsFor (Zipper.current (game model).scenes) model))
        (Camera.translation (game model).camera)
        (Actor.actorsInScene (Just (Zipper.current (game model).scenes).id) (game model).actors)


{-| The conversation's menu (`Engine.Ui.ChoiceMenu`), while it's showing,
in the talk color of the player's side of the conversation.
-}
viewChoiceMenu : PlayingModel -> List (Html Msg)
viewChoiceMenu model =
    case Conversation.menu (game model).conversations |> Maybe.andThen (\shown -> Game.findActor shown.actor (game model) |> Maybe.map (Tuple.pair shown.choices)) of
        Just ( choices, actor ) ->
            [ ChoiceMenu.view { choose = ChoicePicked, color = Actor.talkColor model.world actor } choices ]

        Nothing ->
            []


{-| The game's keys, each only on its own, so a held key doesn't repeat
it (`repeat`) and browser shortcuts like Cmd-D are left alone: `d`
toggles the debug overlay (`Engine.Ui.DebugOverlay`) and the inspector
(`Engine.Ui.Inspector`), in a debug build only (`Settings.buildDebug`), `o` opens the
options dialog (`Engine.Ui.Options`), `1` to `9` pick a conversation's
choice, as DeloresDev's `onKeyYack` does, ESC skips a cutscene, as
DeloresDev's `_keyDown` does, or else leaves a close-up, as DeloresDev's
close-ups' `keyDown` does (`Game.leaveCloseUp`), and `.` skips the line on screen, as in
DeloresDev and TWP (`Game.skipLines`), whatever the input, cutscenes and
conversations included.
-}
shortcutKey : Decode.Decoder Msg
shortcutKey =
    Decode.map5
        (\key repeat ctrl meta alt ->
            if repeat || ctrl || meta || alt then
                Nothing

            else
                case key of
                    "d" ->
                        if Settings.buildDebug then
                            Just DebugOverlayToggled

                        else
                            Nothing

                    "o" ->
                        Just OptionsOpened

                    "Escape" ->
                        Just EscapePressed

                    "." ->
                        Just LinesSkipped

                    _ ->
                        String.toInt key
                            |> Maybe.andThen
                                (\slot ->
                                    if slot >= 1 && slot <= 9 then
                                        Just (ChoicePicked slot)

                                    else
                                        Nothing
                                )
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
                        Decode.fail "not a shortcut key"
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
                        case Dict.get file playing.soundAssets of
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
        Playing playing ->
            Sub.batch
                [ E.onAnimationFrame AnimationFrame

                -- The open options dialog has the keys to itself.
                , if playing.optionsOpen then
                    Sub.none

                  else
                    E.onKeyDown shortcutKey
                ]

        Loading _ ->
            Sub.none

        BootFailed _ ->
            Sub.none


{-| `Browser.element` plus `elm-audio`: the `audio` function declares what
plays, and `withSoundLoads` fetches what it needs. Nothing else here
reads `AudioData`: durations come from the sound table.
-}
main : Program Decode.Value (Audio.Model Msg Model) (Audio.Msg Msg)
main =
    Audio.elementWithAudio
        { init = init >> withSoundLoads
        , view = \_ model -> view model
        , update = \_ msg model -> update msg model |> withSoundLoads
        , subscriptions = \_ model -> subscriptions model
        , audio = \_ model -> audio model
        , audioPort = { toJS = audioPortToJS, fromJS = audioPortFromJS }
        }
