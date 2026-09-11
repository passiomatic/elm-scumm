module Main exposing (main)

import Actor
import AltMath.Vector2 as Vector2
import AltMath.Vector2.Extra as Vector2
import Browser
import Browser.Events as E
import Canvas exposing (..)
import Canvas.Settings.Advanced as Advanced
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor, ActorId, Room, RoomId, Scale, Verb(..), WorldChange(..))
import Engine.Actor as EngineActor
import Engine.Assets as Assets exposing (LoadStatus)
import Engine.Boot as Boot
import Engine.Load as Load
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (Scene)
import Engine.SpriteSheet as SpriteSheet exposing (SpriteSheet)
import Fx exposing (Fx)
import Geometry exposing (Rect)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events.Extra.Mouse as Mouse exposing (Button(..), Event, EventOptions)
import Http
import Hud
import List.Extra as List
import List.Zipper as Zipper exposing (Zipper)
import Math.Matrix4 as Mat4 exposing (Mat4)
-- import Pathfinding
import Room
import SaveGame exposing (SaveGame)
import Set exposing (Set)
import Sprite exposing (Atlas(..))
import Time exposing (Posix)
import Verb
import Viewport exposing (Viewport)
import WebGL
import WebGL.Texture as GLTexture
import World
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (Env, State)


canvasWidth : number
canvasWidth =
    260


canvasHeight : number
canvasHeight =
    192


sceneScaling =
    4


type alias PlayingModel =
    { currentVerb : Verb
    , verbLine : String
    , rooms : Zipper Room
    , actors : Dict ActorId Actor

    -- , signals : Set SignalId
    , textures : Dict String Texture
    , pendingChanges : List WorldChange
    , runLock : Int
    , lastFrameTime : Posix
    , viewport : Viewport
    , sceneScaling : Float
    , hud : Rect
    , fx : Fx
    , zakEnv : Env
    , zakState : State

    -- Rendering assets (`Scene`/`SpriteSheet`/atlas `Texture`) for
    -- whichever rooms have been visited so far, keyed by `RoomId` --
    -- generalizes past the old Diner-only `dinerScene`/`dinerSpriteSheet`
    -- fields. The starting room's `Scene`/`SpriteSheet` are seeded
    -- `Loaded` from `LoadingModel` at `initPlaying` time (its `Texture`
    -- is not -- see `initPlaying`'s own comment); every other room's
    -- three are fetched lazily, triggered once its room becomes current
    -- (see `AnimationFrame`'s `requestSceneAssets` call) and cached here
    -- so revisiting a room never re-fetches. Three separate dicts
    -- (rather than one `Dict RoomId (LoadStatus SceneAssets)`) because
    -- each arrives from an independent fetch that only even knows its
    -- own URL once the previous one has decoded (`Scene.sheet` names the
    -- `SpriteSheet`; `SpriteSheet.image` names the `Texture`) -- so
    -- `sceneAssetsFor` combines all three with `Assets.map2` on lookup
    -- instead of storing them pre-joined.
    , scenes : Dict RoomId (LoadStatus Scene)
    , spriteSheets : Dict RoomId (LoadStatus SpriteSheet)
    , sceneTextures : Dict RoomId (LoadStatus GLTexture.Texture)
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


{-| Looks up a room's `SceneAssets`, combining its independently-tracked
`Scene`/`SpriteSheet`/`Texture` statuses via `Assets.map2` (chained twice,
for lack of a `map3`) -- `Loaded` only once all three have landed,
`Failed` if any has, `Loading` otherwise (including a room nothing has
requested yet, via `Dict.get`'s `Nothing` -> `NotAsked` default).
-}
sceneAssetsFor : RoomId -> PlayingModel -> LoadStatus SceneAssets
sceneAssetsFor roomId model =
    Assets.map2 (\scene spriteSheet -> ( scene, spriteSheet ))
        (Dict.get roomId model.scenes |> Maybe.withDefault Assets.NotAsked)
        (Dict.get roomId model.spriteSheets |> Maybe.withDefault Assets.NotAsked)
        |> Assets.map2 (\( scene, spriteSheet ) texture -> SceneAssets scene spriteSheet texture)
        |> (\combineTexture -> combineTexture (Dict.get roomId model.sceneTextures |> Maybe.withDefault Assets.NotAsked))


{-| Fetches a room's `Scene` (and, once that decodes, its `SpriteSheet`,
and once *that* decodes, its atlas `Texture` -- see the `SceneReceived`/
`SpriteSheetReceived` handlers in `playingUpdate`) if `model.scenes`
doesn't already have it `Loading`/`Loaded`/`Failed` -- a no-op otherwise,
so this is safe to call every time a room becomes current (see
`AnimationFrame`) without ever re-fetching an already-visited room.
-}
requestSceneAssets : RoomId -> PlayingModel -> ( PlayingModel, Cmd Msg )
requestSceneAssets roomId model =
    let
        ( newScenes, sceneCmd ) =
            Assets.request roomId
                model.scenes
                (\id -> Assets.fetchJson (sceneUrl id) Scene.codec (SceneReceived id))

        -- Deliberately re-checked here every time, not just triggered
        -- once from `SceneReceived`'s own handler: a room's `Scene` can
        -- already be `Loaded` the very first time this runs (the
        -- starting room, seeded by `initPlaying`) without its
        -- `SpriteSheet` fetch ever having actually fired yet -- relying
        -- on `SceneReceived` alone to cascade into it would silently
        -- never fetch the starting room's own sprite sheet/texture at
        -- all, since that message only ever arrives once, during
        -- `Loading`, before `model.scenes` (this dict) even exists.
        ( newSpriteSheets, spriteSheetCmd ) =
            case Dict.get roomId newScenes of
                Just (Assets.Loaded scene) ->
                    Assets.request roomId
                        model.spriteSheets
                        (\_ -> Assets.fetchJson (spriteSheetUrl scene.sheet) SpriteSheet.codec (SpriteSheetReceived roomId))

                _ ->
                    ( model.spriteSheets, Cmd.none )

        -- Same reasoning one stage further out: the starting room's
        -- `SpriteSheet` is also pre-seeded `Loaded`, so its atlas
        -- `Texture` fetch has to be triggered from here too, not solely
        -- from `SpriteSheetReceived`'s handler.
        ( newTextures, textureCmd ) =
            case Dict.get roomId newSpriteSheets of
                Just (Assets.Loaded spriteSheet) ->
                    Assets.request roomId
                        model.sceneTextures
                        (\_ -> Assets.fetchTexture (imageUrlFor spriteSheet) (GLTextureReceived roomId))

                _ ->
                    ( model.sceneTextures, Cmd.none )
    in
    ( { model | scenes = newScenes, spriteSheets = newSpriteSheets, sceneTextures = newTextures }
    , Cmd.batch [ sceneCmd, spriteSheetCmd, textureCmd ]
    )


setFx : Fx -> PlayingModel -> PlayingModel
setFx fx model =
    { model | fx = fx }


type Model
    = Loading LoadingModel
    | Playing PlayingModel


{-| Several independent HTTP fetches have to all land before there's
enough to build a `PlayingModel` at all: the save data (`SaveGame`,
always fetched), the starting room's real geometry (`Engine.Scene`,
decoded from `sceneUrl startingRoomId`) and its real sprite-sheet frame
data (`Engine.SpriteSheet`, needed to render that geometry at all), and
every real `.zak` behavior source (`zakSources`, one per
`Engine.Boot.sourceUrls`, in that same order) -- `tryStartPlaying` only
actually starts the game once all of them are `Loaded`. Only
`dinerScene`/`dinerSpriteSheet` concern `startingRoomId` specifically --
every *other* room's `Scene`/`SpriteSheet` is fetched later, lazily, once
it's actually entered (`PlayingModel.scenes`/`.spriteSheets`,
`requestSceneAssets`).
-}
type alias LoadingModel =
    { message : String
    , saveGame : LoadStatus SaveGame
    , dinerScene : LoadStatus Scene
    , dinerSpriteSheet : LoadStatus SpriteSheet
    , zakSources : List (LoadStatus String)
    }


initUrl : String
initUrl =
    "./game/init.json"


{-| The room the game boots directly into -- matches `World.startupScript`'s
own `ChangeRoom Actor.heroId "DinerDoor"`.
-}
startingRoomId : RoomId
startingRoomId =
    "Diner"


{-| A room's real geometry -- fetched the same way `game/init.json`
already is, unlike `Engine.Boot`'s own compiled-in Zak *behavior* sources
(a separate, later "Web loading strategy" piece per `design/Engine
Implementation.md`): this is real, sizeable data naturally suited to the
async-fetch channel that already exists here. Every room's `Scene` lives
at this same `src/Game/<id>.json` path, matching `Diner.json`/
`MainStreet.json`/`AStreet.json` today.
-}
sceneUrl : RoomId -> String
sceneUrl roomId =
    "./src/Game/" ++ roomId ++ ".json"


{-| A sprite sheet's frame data -- fetched the same way `Tools/
SceneStudio.elm` already does (`"./SpriteSheets/" ++ scene.sheet ++
".json"`), needed to render a `Scene`'s geometry at all (frame name ->
pixel rect). Takes the sheet *name* (`Scene.sheet`), not a room id --
they happen to match for every real room so far, but aren't the same
concept.
-}
spriteSheetUrl : String -> String
spriteSheetUrl sheetName =
    "./SpriteSheets/" ++ sheetName ++ ".json"


getSaveGameData : String -> Cmd Msg
getSaveGameData url =
    Assets.fetchJson url SaveGame.codec SaveDataReceived


init : () -> ( Model, Cmd Msg )
init () =
    ( Loading
        { message = "Loading game..."
        , saveGame = Assets.Loading
        , dinerScene = Assets.Loading
        , dinerSpriteSheet = Assets.Loading
        , zakSources = List.map (always Assets.Loading) Boot.sourceUrls
        }
    , Cmd.batch
        (getSaveGameData initUrl
            :: Assets.fetchJson (sceneUrl startingRoomId) Scene.codec (SceneReceived startingRoomId)
            :: Assets.fetchJson (spriteSheetUrl startingRoomId) SpriteSheet.codec (SpriteSheetReceived startingRoomId)
            :: List.indexedMap
                (\index url -> Assets.fetchText url (ZakSourceReceived index))
                Boot.sourceUrls
        )
    )


initPlaying : Scene -> SpriteSheet -> PlayingModel
initPlaying dinerScene dinerSpriteSheet =
    let
        ( zakEnv, zakState ) =
            Interpreter.initialWorld (Dict.union Natives.natives EngineActor.natives)
    in
    { currentVerb = Walk
    , verbLine = ""
    , rooms = World.rooms (Scene.toRoom dinerScene)
    , actors = Dict.empty

    -- , signals = Set.empty
    , textures = Dict.empty
    , pendingChanges = World.startupScript
    , runLock = 0
    , lastFrameTime = Time.millisToPosix 0
    , viewport = Viewport.init canvasWidth canvasHeight canvasWidth canvasHeight
    , sceneScaling = 4
    , hud = Hud.init canvasWidth canvasHeight
    , fx = Fx.none
    , zakEnv = zakEnv
    , zakState = zakState
    , scenes = Dict.singleton dinerScene.name (Assets.Loaded dinerScene)
    , spriteSheets = Dict.singleton dinerScene.name (Assets.Loaded dinerSpriteSheet)

    -- Deliberately NOT seeded `Loaded` here, unlike `scenes`/`spriteSheets`
    -- above: the starting room's atlas `Texture` loads lazily through the
    -- exact same `requestSceneAssets` mechanism every other room's does
    -- (it notices `dinerScene.name`'s `SpriteSheet` is already `Loaded`
    -- from the very first `AnimationFrame` and fetches the texture right
    -- then) -- no special-casing needed for "the first room's texture,"
    -- at the cost of one brief loading flash on boot, same as any other
    -- room's first visit.
    , sceneTextures = Dict.empty
    }


type Msg
    = VerbClicked Verb
    | AnimationFrame Posix
    | RoomTextureLoaded String (Maybe Texture)
    | ActorTextureLoaded String (Maybe Texture)
    | MouseClicked Event
    | MouseMoved Event
    | SaveDataReceived (Result Http.Error SaveGame)
    | SceneReceived RoomId (Result Http.Error Scene)
    | SpriteSheetReceived RoomId (Result Http.Error SpriteSheet)
    | GLTextureReceived RoomId (Result GLTexture.Error GLTexture.Texture)
    | ZakSourceReceived Int (Result Http.Error String)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case model of
        Loading _ ->
            loadingUpdate msg model

        Playing model_ ->
            let
                ( newModel, newMsg ) =
                    playingUpdate msg model_
            in
            ( Playing newModel, newMsg )


loadingUpdate : Msg -> Model -> ( Model, Cmd Msg )
loadingUpdate msg model =
    case ( msg, model ) of
        ( SaveDataReceived (Ok saveGame), Loading loading ) ->
            tryStartPlaying { loading | saveGame = Assets.Loaded saveGame }

        ( SaveDataReceived (Err e), Loading loading ) ->
            ( Loading { loading | saveGame = Assets.Failed ("Oops! Error while loading game data in " ++ initUrl) }, Cmd.none )

        ( SceneReceived roomId (Ok scene), Loading loading ) ->
            tryStartPlaying { loading | dinerScene = Assets.Loaded scene }

        ( SceneReceived roomId (Err e), Loading loading ) ->
            ( Loading { loading | dinerScene = Assets.Failed ("Oops! Error while loading " ++ sceneUrl roomId) }, Cmd.none )

        ( SpriteSheetReceived roomId (Ok spriteSheet), Loading loading ) ->
            tryStartPlaying { loading | dinerSpriteSheet = Assets.Loaded spriteSheet }

        ( SpriteSheetReceived roomId (Err e), Loading loading ) ->
            ( Loading { loading | dinerSpriteSheet = Assets.Failed ("Oops! Error while loading " ++ spriteSheetUrl roomId) }, Cmd.none )

        ( ZakSourceReceived index (Ok source), Loading loading ) ->
            tryStartPlaying { loading | zakSources = List.setAt index (Assets.Loaded source) loading.zakSources }

        ( ZakSourceReceived index (Err e), Loading loading ) ->
            let
                url =
                    List.getAt index Boot.sourceUrls |> Maybe.withDefault "a .zak source"
            in
            ( Loading { loading | zakSources = List.setAt index (Assets.Failed ("Oops! Error while loading " ++ url)) loading.zakSources }
            , Cmd.none
            )

        _ ->
            ( model, Cmd.none )


{-| Only actually starts the game once every independent fetch has landed
(`loading.saveGame`, `loading.dinerScene`, `loading.dinerSpriteSheet`, and
every entry of `loading.zakSources`) -- otherwise just keeps waiting,
whichever ones arrived first. `Failed` also just keeps waiting (matches
the old `Maybe`-based behavior: an error only ever updated the displayed
message, never transitioned to `Playing`) -- `Assets.map2`/`allLoaded`
naturally fold a `Failed` through, so this one `case` covers both "still
loading" and "one of them failed" the same way the old wildcard `_`
branch did.
-}
tryStartPlaying : LoadingModel -> ( Model, Cmd Msg )
tryStartPlaying loading =
    case
        ( Assets.map2 Tuple.pair loading.saveGame (Assets.map2 Tuple.pair loading.dinerScene loading.dinerSpriteSheet)
        , Assets.allLoaded loading.zakSources
        )
    of
        ( Assets.Loaded ( saveGame, ( dinerScene, dinerSpriteSheet ) ), Just zakSources ) ->
            let
                modelAfterRestore =
                    initPlaying dinerScene dinerSpriteSheet
                        |> SaveGame.restore World.actors saveGame

                newModel =
                    case Boot.attachBehaviors zakSources modelAfterRestore.zakEnv modelAfterRestore.zakState modelAfterRestore.actors modelAfterRestore.rooms of
                        Ok ( newActors, newRooms, newZakState ) ->
                            { modelAfterRestore | actors = newActors, rooms = newRooms, zakState = newZakState }

                        Err _ ->
                            -- As if Engine.Boot's sources had defined nothing -- every
                            -- actor/room just keeps using its Elm `Script`/closure
                            -- fallback, same as before this module existed.
                            modelAfterRestore
            in
            -- Ready to play
            ( Playing newModel, Cmd.none )

        _ ->
            ( Loading loading, Cmd.none )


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
                    Engine.actorsInRoom (Just room.id) model.actors

                newModel =
                    List.foldl
                        (\a accum ->
                            let
                                ( runLock, newActor ) =
                                    Actor.update dt a
                            in
                            { accum | actors = Dict.insert a.id newActor accum.actors }
                                |> Engine.updateRunLock runLock
                        )
                        model
                        actors
                        |> Fx.update dt
                        |> applyChanges dt
                        |> Viewport.update dt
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
                ( modelWithAssetsRequested, assetsCmd ) =
                    requestSceneAssets (Zipper.current newModel.rooms).id newModel
            in
            ( { modelWithAssetsRequested | lastFrameTime = time }
            , assetsCmd
            )

        MouseMoved event ->
            let
                room =
                    Zipper.current model.rooms

                roomPoint =
                    toRoomPoint event.offsetPos model.viewport

                foundActors =
                    -- Rough check with HUD geometry first
                    if Geometry.isPointInside roomPoint model.hud then
                        Engine.inventory model.actors

                    else
                        Engine.actorsInRoom (Just room.id) model.actors
            in
            case Actor.findAt roomPoint foundActors of
                target :: _ ->
                    -- Found an actor under the cursor
                    ( { model
                        | verbLine = Verb.line model.currentVerb model.actors ++ " " ++ target.name
                      }
                    , Cmd.none
                    )

                [] ->
                    ( { model | verbLine = Verb.line model.currentVerb model.actors }
                    , Cmd.none
                    )

        MouseClicked event ->
            let
                room =
                    Zipper.current model.rooms

                roomPoint =
                    toRoomPoint event.offsetPos model.viewport

                ( inInventory, foundActors ) =
                    -- Rough check with HUD geometry first
                    if Geometry.isPointInside roomPoint model.hud then
                        ( True, Engine.inventory model.actors )

                    else
                        ( False, Engine.actorsInRoom (Just room.id) model.actors )
            in
            -- Don't start another script if we still consuming
            --    changes from previous run
            if List.isEmpty model.pendingChanges then
                case Actor.findAt roomPoint foundActors of
                    target :: _ ->
                        -- Found a clicked actor
                        let
                            verb =
                                if event.button == SecondButton then
                                    target.defaultVerb

                                else
                                    model.currentVerb
                        in
                        if inInventory && verb == Use then
                            -- Trigger Use X with...
                            let
                                newVerb =
                                    UseWith target.id
                            in
                            ( { model
                                | currentVerb = newVerb
                                , verbLine = Verb.line newVerb model.actors
                              }
                            , Cmd.none
                            )

                        else
                            let
                                ( changes, newZakState ) =
                                    Actor.runScript verb target model
                            in
                            ( { model | pendingChanges = changes, zakState = newZakState }
                            , Cmd.none
                            )

                    [] ->
                        -- Clicked on room instead
                        let
                            changes =
                                case Actor.get Actor.heroId model.actors of
                                    Just hero ->
                                        if Actor.isCloseTo roomPoint hero then
                                            []

                                        else
                                            [ ActorWalkTo Actor.heroId roomPoint False
                                            ]

                                    Nothing ->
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

        VerbClicked newVerb ->
            ( { model
                | currentVerb = newVerb
              }
            , Cmd.none
            )

        ActorTextureLoaded url maybeTexture ->
            let
                newActors =
                    Dict.map
                        (\_ actor ->
                            case actor.atlas of
                                FromUrl value ->
                                    if value == url then
                                        case maybeTexture of
                                            Just texture ->
                                                { actor | atlas = Loaded texture }

                                            _ ->
                                                -- @@TODO Turn into atlas = Atlas.Error "Cannot load..."
                                                actor

                                    else
                                        actor

                                _ ->
                                    actor
                        )
                        model.actors
            in
            ( { model | actors = newActors }, Cmd.none )

        RoomTextureLoaded name maybeTexture ->
            let
                newTextures =
                    case maybeTexture of
                        Just texture ->
                            Dict.insert name texture model.textures

                        Nothing ->
                            -- Debug.log ("Cannot find texture " ++ name) model.textures
                            model.textures
            in
            ( { model | textures = newTextures }, Cmd.none )

        SceneReceived roomId (Ok scene) ->
            -- Just records the result -- `requestSceneAssets` (called
            -- every `AnimationFrame`) is what notices this landed and
            -- advances to the next stage (the matching `SpriteSheet`
            -- fetch), so this doesn't need to trigger anything itself.
            ( { model | scenes = Dict.insert roomId (Assets.Loaded scene) model.scenes }
            , Cmd.none
            )

        SceneReceived roomId (Err _) ->
            ( { model | scenes = Dict.insert roomId (Assets.Failed ("Oops! Error while loading " ++ sceneUrl roomId)) model.scenes }
            , Cmd.none
            )

        SpriteSheetReceived roomId (Ok spriteSheet) ->
            -- Same reasoning as `SceneReceived`'s `Ok` case above --
            -- `requestSceneAssets` advances to the final stage (the
            -- atlas `Texture` fetch) once it sees this landed.
            ( { model | spriteSheets = Dict.insert roomId (Assets.Loaded spriteSheet) model.spriteSheets }
            , Cmd.none
            )

        SpriteSheetReceived roomId (Err _) ->
            ( { model | spriteSheets = Dict.insert roomId (Assets.Failed ("Oops! Error while loading sprite sheet for " ++ roomId)) model.spriteSheets }
            , Cmd.none
            )

        GLTextureReceived roomId (Ok texture) ->
            ( { model | sceneTextures = Dict.insert roomId (Assets.Loaded texture) model.sceneTextures }
            , Cmd.none
            )

        GLTextureReceived roomId (Err _) ->
            ( { model | sceneTextures = Dict.insert roomId (Assets.Failed ("Oops! Error while loading atlas texture for " ++ roomId)) model.sceneTextures }
            , Cmd.none
            )

        _ ->
            ( model, Cmd.none )


applyChanges : Float -> PlayingModel -> PlayingModel
applyChanges dt model =
    applyChangesHelp dt model.pendingChanges model


{-| Advances every currently-suspended Zak thread by one scheduler step
(same as `Tools/ZakRunner.elm`'s own `Tick` handler), then drains and
applies whatever `Engine.Actor`'s natives (`say_line`/`shut_up`/`walk_to`)
queued this tick — the "point 3" effect bridge: `Interpreter.drainEffects`
hands back plain `Effect`s, `Engine.Load.toWorldChange` decodes each into
a real `WorldChange` (silently dropping anything unrecognized — there's
no script left running by this point to raise an error against), and the
result joins `pendingChanges` the same way a click-driven verb script's
own changes already do.

No script actually *calls* into this world yet — nothing calls
`Interpreter.run`/`runIncremental` from this module, so `model.zakState`
starts and stays threadless until dispatch (a separate, not-yet-built
piece) exists — but ticking/draining unconditionally, every frame, from
day one means this whole path is already live and exercised by the time
dispatch lands, rather than a second integration step done later.

Per-thread runtime errors from a bad resume are silently dropped, same
as `ZakRunner`'s own choice and for the same reason — nothing here has
a second, parallel error channel to surface them through yet.
-}
tickZak : Float -> PlayingModel -> PlayingModel
tickZak dt model =
    let
        ( state1, _ ) =
            Interpreter.tick dt model.zakState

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
                    ActorSay actorId text wait ->
                        let
                            newActors =
                                Engine.updateActor actorId (Actor.setBalloon text wait) model.actors

                            newModel =
                                { model
                                    | actors = newActors
                                }
                                    |> Engine.updateRunLock
                                        (if wait then
                                            1

                                         else
                                            0
                                        )
                        in
                        applyChangesHelp dt rest newModel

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
                                            |> Actor.setRoom Room.inventoryId
                                            |> Actor.setPosition newPosition
                                    )
                                    model.actors
                        in
                        applyChangesHelp dt rest { model | actors = newActors }

                    ActorWalkTo actorId target wait ->
                        let
                            newActors =
                                Engine.updateActor actorId
                                    (Actor.walkTo target)
                                    model.actors

                            newModel =
                                { model
                                    | actors = newActors
                                }
                                    |> Engine.updateRunLock
                                        (if wait then
                                            1

                                         else
                                            0
                                        )
                        in
                        applyChangesHelp dt rest newModel

                    ChangeRoom actorId doorId ->
                        let
                            door =
                                Actor.getSafe doorId model.actors
                        in
                        case door.roomId of
                            Just roomId ->
                                case Room.find roomId model.rooms of
                                    Just newRooms ->
                                        let
                                            room =
                                                Zipper.current newRooms

                                            newViewport =
                                                Viewport.init canvasWidth canvasHeight room.width room.height
                                                    |> Viewport.setFollowMode actorId

                                            newActors =
                                                Engine.updateActor actorId (Actor.placeIntoRoom (Actor.absUsePosition door) (Direction.opposite door.useDirection) roomId) model.actors

                                            -- Queue changes found in room "exit" and "enter" scripts
                                            -- (Zak-first, same fallback shape Actor.runScript uses)
                                            ( exitChanges, zakState1 ) =
                                                Room.runExit room actorId model.zakState

                                            ( enterChanges, zakState2 ) =
                                                Room.runEnter room actorId zakState1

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

                    ActorSetSprite actorId spriteIndex ->
                        let
                            newActors =
                                Engine.updateActor actorId
                                    (\actor ->
                                        let
                                            newSprites =
                                                case Zipper.findFirst (\( index, _ ) -> index == spriteIndex) actor.sprites of
                                                    Just zipper ->
                                                        zipper

                                                    Nothing ->
                                                        Zipper.first actor.sprites
                                        in
                                        { actor | sprites = newSprites }
                                    )
                                    model.actors
                        in
                        -- WorldChange exhausted, pop it from list and continue
                        applyChangesHelp dt rest { model | actors = newActors }

                    ActorTagUpdate actorId fn ->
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
                                Engine.updateActor actorId
                                    (\actor ->
                                        let
                                            spriteIndex =
                                                Direction.toInt direction

                                            newSprites =
                                                case Zipper.findFirst (\( index, _ ) -> index == spriteIndex) actor.sprites of
                                                    Just zipper ->
                                                        zipper

                                                    Nothing ->
                                                        Zipper.first actor.sprites
                                        in
                                        actor
                                            |> Actor.setDirection direction
                                            |> Actor.setSprites newSprites
                                    )
                                    model.actors
                        in
                        applyChangesHelp dt rest { model | actors = newActors }

                    ScriptError _ ->
                        applyChangesHelp dt rest model

                    SilenceAllActors ->
                        applyChangesHelp dt rest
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


toRoomPoint point viewport =
    point
        |> Geometry.toVec2
        |> Vector2.scale (1 / sceneScaling)
        |> Vector2.add (Viewport.translation viewport)


view model =
    case model of
        Playing model_ ->
            playingView model_

        Loading loading ->
            H.main_ []
                [ H.div [ A.class "loading" ] [ H.text loading.message ]
                ]


playingView : PlayingModel -> Html Msg
playingView model =
    H.main_ []
        [ H.div [ A.class "room" ]
            [ sceneView model
            , hudView model
            ]
        ]


canvasOptions : Zipper Room -> { width : Int, height : Int, textures : List (Texture.Source Msg) }
canvasOptions rooms =
    let
        textures =
            List.concat
                [ World.roomTextures rooms RoomTextureLoaded
                , World.actorTextures ActorTextureLoaded
                ]
    in
    { width = canvasWidth * sceneScaling
    , height = canvasHeight * sceneScaling
    , textures = textures
    }


mouseOptions : EventOptions
mouseOptions =
    { stopPropagation = True
    , preventDefault = True
    }


sceneView : PlayingModel -> Html Msg
sceneView model =
    let
        room =
            Zipper.current model.rooms

        actors =
            Engine.actorsInRoom (Just room.id) model.actors

        -- A room whose real `Scene`/`SpriteSheet` have both loaded renders
        -- via HTML/CSS (Engine.Scene's own view functions, an interim step
        -- before a real WebGL renderer -- see design/Engine
        -- Implementation.md) instead of Room.render's flat-PNG/placeholder
        -- Canvas drawing. Every other room (no matching Scene yet, or
        -- still loading/failed -- see `requestSceneAssets`) falls back to
        -- that Canvas path unchanged.
        maybeSceneAssets =
            case sceneAssetsFor room.id model of
                Assets.Loaded assets ->
                    Just assets

                _ ->
                    Nothing

        attrs =
            [ A.class "room__canvas"
            , A.tabindex 0
            , Mouse.onClick MouseClicked
            , Mouse.onWithOptions "contextmenu" mouseOptions MouseClicked
            , Mouse.onMove MouseMoved
            ]
    in
    H.div
        [ A.style "position" "relative"

        -- Establishes a real stacking context (position:relative alone
        -- doesn't) so the negative/positive z-index scene layers below
        -- stay scoped to *this* wrapper -- without it, a negative
        -- z-index child can escape to the page's own root stacking
        -- context instead of just sitting behind this wrapper's canvas.
        , A.style "z-index" "0"
        ]
        (List.concat
            [ case maybeSceneAssets of
                Just assets ->
                    [ webglLayer -1 (Scene.entitiesBehindActors projection (Viewport.translation model.viewport) assets.texture assets.spriteSheet assets.scene) ]

                Nothing ->
                    []
            , [ Canvas.toHtmlWith
                    (canvasOptions model.rooms)
                    attrs
                    [ Canvas.group
                        [ Advanced.transform
                            -- It is important to first scale *then* translate
                            --   so we can keep logical (game) px values while
                            --   doing viewport movement.
                            [ Advanced.scale sceneScaling sceneScaling
                            , Viewport.toTransform model.viewport
                            ]
                        , Advanced.imageSmoothing False
                        ]
                        [ case maybeSceneAssets of
                            Just _ ->
                                Canvas.clear ( -2000, -2000 ) 4000 4000

                            Nothing ->
                                Room.render room model.textures
                        , renderActors model.lastFrameTime room.scaling actors
                        , Fx.render model.fx canvasWidth canvasHeight
                        ]
                    , Canvas.group
                        -- Do not move HUD with viewport
                        [ Advanced.transform [ Advanced.scale sceneScaling sceneScaling ]
                        , Advanced.imageSmoothing False
                        ]
                        [ Hud.render model ]
                    ]
              ]
            , case maybeSceneAssets of
                Just assets ->
                    [ webglLayer 1 (Scene.entitiesInFrontOfActors projection (Viewport.translation model.viewport) assets.texture assets.spriteSheet assets.scene) ]

                Nothing ->
                    []
            , renderBalloons model
            ]
        )


{-| An orthographic projection mapping room-space pixels (top-left
origin, X right, Y down -- the same logical `canvasWidth`x`canvasHeight`
window `Viewport`/the `Canvas` group already render into) to WebGL clip
space. `bottom`/`top` are swapped from what "top-left origin, Y-down"
would naively suggest (`0` then `canvasHeight`) specifically to flip Y --
WebGL's own clip space has Y pointing *up*, so without this swap
everything would render upside down relative to the `Canvas`-drawn
actors sharing the same camera-subtracted coordinates. A top-level CAF
(no arguments), so Elm computes this matrix once, not once per frame.
-}
projection : Mat4
projection =
    Mat4.makeOrtho2D 0 canvasWidth canvasHeight 0


{-| One WebGL canvas layer, stacked at the exact same position as the
`elm-canvas` canvas it shares the DOM with (`position: absolute; top:0;
left:0`, same trick `sceneHtmlLayer` used for the HTML/CSS renderer it
replaces) -- `zIndex < 0` paints behind the `Canvas`-drawn actors,
`zIndex > 0` in front, per ordinary CSS stacking rules (see
`sceneHtmlLayer`'s own now-removed doc for why that's true of the
`elm-canvas` canvas specifically: it sets no `position`/`z-index` of its
own). Sized to exactly match `canvasOptions`' own `Canvas.toHtmlWith`
buffer size (`canvasWidth`/`canvasHeight` times `sceneScaling`) so the
two canvases' pixels line up 1:1 -- `projection` alone (mapping logical
`canvasWidth`x`canvasHeight` room-space units to the whole clip-space
window) is what makes the GPU upscale by `sceneScaling`, no separate CSS
`transform: scale(...)` needed here unlike the HTML/CSS layer it
replaces.
-}
webglLayer : Int -> List WebGL.Entity -> Html Msg
webglLayer zIndex entities =
    WebGL.toHtmlWith
        [ WebGL.alpha True, WebGL.clearColor 0 0 0 0 ]
        [ A.width (canvasWidth * sceneScaling)
        , A.height (canvasHeight * sceneScaling)
        , A.style "position" "absolute"
        , A.style "top" "0"
        , A.style "left" "0"
        , A.style "z-index" (String.fromInt zIndex)
        , A.style "pointer-events" "none"
        ]
        entities


{-| A sprite sheet's atlas image (`SpriteSheets/<image>`, per its own
`meta.image`) -- a plain CSS `background-image` URL the browser fetches
itself, no separate `Http.get`/`Canvas.Texture` needed for the pixels
themselves, only for the sheet's own frame-rect JSON (`spriteSheetUrl`).
-}
imageUrlFor : SpriteSheet -> String
imageUrlFor spriteSheet =
    "./SpriteSheets/" ++ spriteSheet.image


{-| Wraps one of `Engine.Scene`'s HTML layers so it stays pixel-aligned
with the canvas as the camera pans (camera translation is handled inside
`Engine.Scene`'s own view functions, per-element -- this wrapper only
ever needs the uniform pixel `scale`) and sits at the right stacking
position relative to it: `zIndex < 0` paints behind the (unpositioned,
so always mid-stack) canvas element, `zIndex > 0` paints in front of it,
per ordinary CSS stacking rules -- confirmed against `.room__canvas`'s
own CSS, which sets no `position`/`z-index` of its own, and `.balloon`'s
`z-index: 10`, safely above either.
-}
sceneHtmlLayer : Int -> Html Never -> Html Msg
sceneHtmlLayer zIndex content =
    H.div
        [ A.style "position" "absolute"
        , A.style "top" "0"
        , A.style "left" "0"
        , A.style "z-index" (String.fromInt zIndex)
        , A.style "transform" ("scale(" ++ String.fromFloat sceneScaling ++ ")")
        , A.style "transform-origin" "top left"
        , A.style "pointer-events" "none"
        ]
        [ H.map never content ]


{-| Sort actors using pivot Y position leveraging the painter algo.
-}
renderActors : Posix -> Scale -> List Actor -> Renderable
renderActors time scaling actors =
    actors
        |> List.filterMap
            (\actor ->
                if actor.visible then
                    let
                        -- Take absolute pivot position as reference
                        pivotPosition =
                            Actor.absPivot actor

                        scaleFactor =
                            if actor.allowsScaling then
                                let
                                    fraction =
                                        (pivotPosition.y - scaling.minY) / (scaling.maxY - scaling.minY)
                                in
                                Geometry.lerp scaling.minScale scaling.maxScale fraction
                                    |> clamp scaling.minScale scaling.maxScale

                            else
                                1.0
                    in
                    -- Use zOrder as multipler to move forward actor regardless of Y positiion
                    Just ( pivotPosition.y * actor.zOrder, Actor.render time scaleFactor actor )

                else
                    Nothing
            )
        |> List.sortBy (\( y, _ ) -> y)
        |> List.map Tuple.second
        |> Canvas.group []



-- renderBalloon : PlayingModel -> Html Msg
-- renderBalloon { balloon, viewport, actors } =
--     case balloon of
--         Balloon data ->
--             let
--                 actor =
--                     Actor.getSafe data.actorId actors
--                 position =
--                     -- Put balloon a bit higher than actor
--                     Vector2.add actor.position (vec2 (actor.hitBox.width / 2) -8)
--                 actorName =
--                     if actor.id == Actor.heroId then
--                         ""
--                     else
--                         actor.name ++ ": "
--                 p =
--                     Vector2.sub position (Viewport.translation viewport)
--                         |> Vector2.scale sceneScaling
--             in
--             H.div
--                 [ A.class "balloon"
--                 , A.style "top" (String.fromFloat p.y ++ "px")
--                 , A.style "left" (String.fromFloat p.x ++ "px")
--                 , A.style "color" (Color.toCssString data.color)
--                 ]
--                 [ H.div [ A.class "balloon__content" ] [ H.text (actorName ++ data.text) ]
--                 ]
--         Silent ->
--             H.text ""


renderBalloons : PlayingModel -> List (Html Msg)
renderBalloons { viewport, actors } =
    let
        translation =
            Viewport.translation viewport
    in
    Dict.map (\_ actor -> Actor.renderBalloon actor translation)
        actors
        |> Dict.values


-- renderCamera : Camera -> Renderable
-- renderCamera c =
--     let
--         r =
--             6
--     in
--     Canvas.shapes [ Setting.stroke Color.darkOrange ]
--         [ Canvas.path ( c.x, c.y - r / 2 )
--             [ Canvas.lineTo ( c.x, c.y + r / 2 )
--             , Canvas.moveTo ( c.x - r / 2, c.y )
--             , Canvas.lineTo ( c.x + r / 2, c.y )
--             ]
--         , Canvas.circle ( c.x, c.y ) r
--         ]


hudView model =
    H.div
        [ A.class ""
        ]
        [ -- H.div [ A.class "verb-line" ] [ H.text model.verbLine ]
          H.div
            [ A.class "hud"
            ]
            [ H.div [ A.class "hud__verbs" ] (verbsView model.currentVerb)

            -- , H.div [ A.class "hud__inventory" ] (inventoryView items)
            ]
        ]


verbsView current =
    List.map
        (\tagger ->
            H.button
                [ A.type_ "button"
                , A.classList
                    [ ( "current", tagger == current )
                    ]
                , Mouse.onClick (\_ -> VerbClicked tagger)
                ]
                [ H.text (Verb.name tagger) ]
        )
        Verb.verbs


subscriptions : Model -> Sub Msg
subscriptions model =
    case model of
        Playing _ ->
            E.onAnimationFrame AnimationFrame

        Loading _ ->
            Sub.none


main : Program () Model Msg
main =
    Browser.element
        { init = init
        , view = view
        , update = update
        , subscriptions = subscriptions
        }
