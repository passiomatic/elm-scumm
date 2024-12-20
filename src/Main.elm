module Main exposing (main)

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Browser
import Browser.Events as E
import Canvas exposing (..)
import Canvas.Settings as Settings exposing (..)
import Canvas.Settings.Advanced as Advanced
import Canvas.Settings.Line as Line
import Canvas.Texture as Texture exposing (Texture)
import Codec
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Editor exposing (Config, Drag(..))
import Engine exposing (Actor, ActorId, Balloon(..), Room, Scale, Verb(..), WorldChange(..))
import File.Download as Download
import Fx exposing (Fx)
import Geometry exposing (Rect)
import Html as H exposing (..)
import Html.Attributes as A exposing (..)
import Html.Events.Extra.Mouse as Mouse exposing (Button(..), Event, EventOptions)
import Http
import Hud
import Keyboard exposing (Key(..))
import List.Extra as List
import List.Zipper as Zipper exposing (Zipper)
import Room
import SaveGame exposing (SaveGame)
import Set exposing (Set)
import Sprite
import Time exposing (Posix)
import Verb
import Viewport exposing (Viewport)
import World


canvasWidth : number
canvasWidth =
    260


canvasHeight : number
canvasHeight =
    192


sceneScaling =
    4


type alias PlayingModel =
    { balloon : Balloon
    , currentVerb : Verb
    , verbLine : String
    , rooms : Zipper Room
    , actors : Dict ActorId Actor

    -- , signals : Set SignalId
    , textures : Dict String Texture
    , pendingChanges : List WorldChange
    , run : Bool
    , lastFrameTime : Posix
    , viewport : Viewport
    , debug : Bool
    , editing : Bool
    , editor : Editor.Model
    , pressedKeys : List Key
    , sceneScaling : Float
    , hud : Rect
    , fx : Fx
    }


type Model
    = Loading String
    | Playing PlayingModel


initUrl : String
initUrl =
    "./game/init.json"


getSaveGameData : String -> Cmd Msg
getSaveGameData url =
    Http.get
        { url = url
        , expect = Http.expectJson SaveDataReceived (Codec.decoder SaveGame.codec)
        }


init : Bool -> ( Model, Cmd Msg )
init debug =
    ( Loading "Loading game...", getSaveGameData initUrl )


initPlaying =
    { balloon = Silent
    , currentVerb = Walk
    , verbLine = ""
    , rooms = World.rooms
    , actors = Dict.empty

    -- , signals = Set.empty
    , textures = Dict.empty
    , pendingChanges = World.startupScript
    , run = True
    , lastFrameTime = Time.millisToPosix 0
    , viewport = Viewport.init canvasWidth canvasHeight canvasWidth canvasHeight
    , debug = True
    , editing = False
    , editor = Editor.initModel
    , pressedKeys = []
    , sceneScaling = 4
    , hud = Hud.init canvasWidth canvasHeight
    , fx = Fx.none
    }


type Msg
    = VerbClicked Verb
    | InspectorTogglerClicked Bool
    | InspectorDownloadClicked
    | InspectorAddClicked ActorId
    | InspectorUpdateActorString (String -> Actor -> Actor) ActorId String
    | InspectorUpdateActorDirection (Direction -> Actor -> Actor) ActorId Direction
    | InspectorUpdateActorVec2 (Vec2 -> Actor -> Actor) ActorId Vec2
    | InspectorUpdateActorBool (Bool -> Actor -> Actor) ActorId Bool
    | AnimationFrame Posix
    | TextureLoaded String (Maybe Texture)
    | MouseClicked Event
    | MouseMoved Event
    | MouseButtonDown Event
    | MouseButtonUp Event
    | KeyMsg Keyboard.Msg
    | SaveDataReceived (Result Http.Error SaveGame)


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case model of
        Loading _ ->
            loadingUpdate msg model

        Playing model_ ->
            let
                ( newModel, newMsg ) =
                    if model_.debug && model_.editing then
                        editingUpdate msg model_

                    else
                        playingUpdate msg model_
            in
            ( Playing newModel, newMsg )


editingUpdate : Msg -> PlayingModel -> ( PlayingModel, Cmd Msg )
editingUpdate msg model =
    case msg of
        InspectorUpdateActorBool setter actorId newValue ->
            let
                newActors =
                    Engine.updateActor actorId
                        (setter newValue)
                        model.actors
            in
            ( { model | actors = newActors }, Cmd.none )

        InspectorUpdateActorDirection setter actorId newValue ->
            let
                newActors =
                    Engine.updateActor actorId
                        (setter newValue)
                        model.actors
            in
            ( { model | actors = newActors }, Cmd.none )

        InspectorUpdateActorVec2 setter actorId newValue ->
            let
                newActors =
                    Engine.updateActor actorId
                        (setter newValue)
                        model.actors
            in
            ( { model | actors = newActors }, Cmd.none )

        InspectorUpdateActorString setter actorId newValue ->
            let
                newActors =
                    Engine.updateActor actorId
                        (setter newValue)
                        model.actors
            in
            ( { model | actors = newActors }, Cmd.none )

        InspectorAddClicked newActorId ->
            let
                room =
                    Zipper.current model.rooms

                position =
                    vec2 (room.width / 2) (room.height / 2)

                newActors =
                    Engine.updateActor newActorId
                        (\a ->
                            let
                                { width, height } =
                                    case Dict.get a.atlasUrl model.textures of
                                        Just texture ->
                                            Actor.dimensions a texture

                                        Nothing ->
                                            -- @@TODO Use future actor.texture to bypass the case ... of
                                            { width = 20, height = 20 }

                                hitBox =
                                    Rect Vector2.zero width height
                            in
                            a
                                |> Actor.setRoom room.id
                                |> Actor.setPosition position
                                |> Actor.setHitBox hitBox
                        )
                        model.actors
            in
            ( { model | actors = newActors }, Cmd.none )

        KeyMsg keyMsg ->
            ( { model | pressedKeys = Keyboard.update keyMsg model.pressedKeys }
            , Cmd.none
            )

        InspectorTogglerClicked editing ->
            ( { model | editing = editing }
            , Cmd.none
            )

        InspectorDownloadClicked ->
            ( model
            , saveCmd (SaveGame.toString model)
            )

        MouseButtonDown event ->
            let
                room =
                    Zipper.current model.rooms

                roomActors_ =
                    Engine.actorsInRoom (Just room.id) model.actors

                roomPoint =
                    toRoomPoint event.offsetPos model.viewport
            in
            -- Select actor under the cursor
            case Actor.findAt roomPoint roomActors_ of
                target :: _ ->
                    let
                        offset =
                            Vector2.sub roomPoint target.position
                    in
                    ( { model | editor = Editor.setDrag (Dragging target.id offset) model.editor }
                    , Cmd.none
                    )

                [] ->
                    ( model
                    , Cmd.none
                    )

        MouseButtonUp _ ->
            -- Stop dragging actor
            ( { model | editor = Editor.setDrag None model.editor }
            , Cmd.none
            )

        MouseMoved event ->
            let
                roomPoint =
                    toRoomPoint event.offsetPos model.viewport
            in
            case model.editor.drag of
                Dragging actorId offset ->
                    let
                        newPosition =
                            Vector2.sub roomPoint offset
                                |> Vector2.round_

                        newActors =
                            Engine.updateActor actorId
                                (\a ->
                                    if event.keys.alt then
                                        let
                                            p =
                                                Vector2.sub newPosition a.position
                                        in
                                        Actor.setHitBox (Rect p a.hitBox.width a.hitBox.height) a

                                    else
                                        Actor.setPosition newPosition a
                                )
                                model.actors
                    in
                    ( { model | actors = newActors }
                    , Cmd.none
                    )

                None ->
                    ( model
                    , Cmd.none
                    )

        MouseClicked event ->
            let
                room =
                    Zipper.current model.rooms

                roomActors_ =
                    Engine.actorsInRoom (Just room.id) model.actors

                roomPoint =
                    toRoomPoint event.offsetPos model.viewport
            in
            -- Select actor on editor
            case Actor.findAt roomPoint roomActors_ of
                target :: _ ->
                    ( { model | editor = Editor.setActor (Just target.id) model.editor }
                    , Cmd.none
                    )

                [] ->
                    ( { model | editor = Editor.setActor Nothing model.editor }
                    , Cmd.none
                    )

        _ ->
            ( model, Cmd.none )


saveCmd : String -> Cmd msg
saveCmd json =
    Download.string "init.json" "application/json" json


loadingUpdate : Msg -> Model -> ( Model, Cmd Msg )
loadingUpdate msg model =
    case msg of
        SaveDataReceived (Ok saveGame) ->
            let
                newModel =
                    initPlaying
                        |> SaveGame.restore World.actors saveGame
            in
            -- Ready to play
            ( Playing newModel, Cmd.none )

        SaveDataReceived (Err e) ->
            -- let
            --     _ =
            --         Debug.log "Error loading game data" e
            -- in
            ( Loading ("Oops! Error while loading game data in " ++ initUrl), Cmd.none )

        _ ->
            ( model, Cmd.none )


playingUpdate : Msg -> PlayingModel -> ( PlayingModel, Cmd Msg )
playingUpdate msg model =
    case msg of
        InspectorTogglerClicked editing ->
            ( { model | editing = editing }
            , Cmd.none
            )

        AnimationFrame time ->
            let
                -- Turn into seconds
                dt =
                    toFloat (Time.posixToMillis time - Time.posixToMillis model.lastFrameTime) / 1000

                -- room =
                --     Zipper.current model.rooms
                -- actors =
                --     Engine.actorsInRoom (Just room.id) model.actors
                newModel =
                    -- Run changes for all actors in the room, then process "global" changes
                    -- List.foldl (\a accum -> applyChanges dt a.pendingChanges accum) model actors
                    --     |> applyChanges dt model.pendingChanges
                    --     |> Viewport.update dt
                    applyChanges dt model
                        |> Fx.update dt
                        |> Viewport.update dt

                newBalloon =
                    updateBalloon dt newModel.balloon
            in
            ( { newModel | balloon = newBalloon, lastFrameTime = time }
            , Cmd.none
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
                                changes =
                                    Actor.runScript verb target model
                            in
                            ( { model
                                | pendingChanges = changes
                                , editor = Editor.logScript ("Actor." ++ Verb.name verb) changes model.editor
                              }
                            , Cmd.none
                            )

                    [] ->
                        -- Clicked on room instead
                        let
                            hero =
                                Actor.getSafe Actor.heroId model.actors

                            changes =
                                if Actor.isCloseTo roomPoint hero then
                                    []

                                else
                                    [ StartActorWalkTo Actor.heroId roomPoint
                                    ]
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

        TextureLoaded name maybeTexture ->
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

        _ ->
            ( model, Cmd.none )


updateBalloon : Float -> Balloon -> Balloon
updateBalloon dt balloon =
    case balloon of
        Balloon data ->
            if data.timeout > 0 then
                Balloon { data | timeout = data.timeout - dt }

            else
                Silent

        Silent ->
            balloon


applyChanges : Float -> PlayingModel -> PlayingModel
applyChanges dt model =
    applyChangesHelp dt model.pendingChanges model

applyChangesHelp : Float -> List WorldChange -> PlayingModel -> PlayingModel
applyChangesHelp dt changes model =
    if model.run then
        case changes of
            change :: rest ->
                case change of
                    ActorSay actorId text timeout ->
                        let
                            color =
                                -- @@TODO use ActorDef.textColor
                                if actorId == Actor.heroId then
                                    Color.white

                                else
                                    Color.yellow

                            data =
                                { actorId = actorId
                                , color = color
                                , text = text
                                , timeout = timeout
                                }
                        in
                        -- WorldChange exhausted, pop it from list and continue
                        applyChangesHelp dt rest { model | balloon = Balloon data }

                    -- ActorSay actorId text timeout ->
                    --     -- Timeout expired?
                    --     if timeout > 0 then
                    --         let
                    --             newChanges =
                    --                 ActorSay actorId text (timeout - dt) :: rest
                    --             actor =
                    --                 Actor.getSafe actorId model.actors
                    --             position =
                    --                 -- Put balloon a bit higher than actor
                    --                 Vector2.add actor.position (vec2 (actor.hitBox.width / 2) -8)
                    --             color =
                    --                 -- @@TODO use ActorDef.textColor
                    --                 if actorId == Actor.heroId then
                    --                     Color.white
                    --                 else
                    --                     Color.yellow
                    --             data =
                    --                 { actorId = actorId
                    --                 , color = color
                    --                 , text = text
                    --                 , timeout = timeout
                    --                 }
                    --         in
                    --         { model | balloon = Balloon data, pendingChanges = newChanges }
                    --     else
                    --         -- WorldChange exhausted, pop it from list and continue
                    --         applyChangesHelp dt rest { model | balloon = Silent }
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

                    StartActorWalkTo id target ->
                        let
                            actor =
                                Actor.getSafe id model.actors

                            -- Honor actor's pivot
                            p =
                                Vector2.sub target actor.pivot

                            d =
                                Vector2.direction p actor.position

                            direction =
                                Vector2.toDirection d

                            spriteIndex =
                                Direction.toInt direction + Sprite.walkIndex

                            newSprites =
                                Zipper.findFirst (\( index, _ ) -> index == spriteIndex) actor.sprites
                                    |> Maybe.withDefault actor.sprites

                            newActors =
                                Engine.updateActor data.movingActorId
                                    (Actor.setDirection direction >> Actor.setSprites newSprites)
                                    model.actors

                            data =
                                { movingActorId = id

                                -- , dir = d
                                , startingDir = d
                                , target = p
                                }
                        in
                        -- Replace current change and start walking
                        applyChangesHelp dt (ActorWalkingTo data :: rest) { model | actors = newActors }

                    ActorWalkingTo data ->
                        let
                            actor =
                                Actor.getSafe data.movingActorId model.actors

                            d =
                                Vector2.direction data.target actor.position
                        in
                        -- Crossed target already?
                        if Vector2.dot data.startingDir d > 0 then
                            let
                                newActors =
                                    Engine.updateActor data.movingActorId
                                        (Actor.moveTo dt data.startingDir)
                                        model.actors
                            in
                            -- Keep current world changes for next frame
                            { model
                                | actors = newActors
                                , pendingChanges = change :: rest
                            }

                        else
                            let
                                direction =
                                    Vector2.toDirection data.startingDir

                                spriteIndex =
                                    Direction.toInt direction

                                newSprites =
                                    Zipper.findFirst (\( index, _ ) -> index == spriteIndex) actor.sprites
                                        |> Maybe.withDefault actor.sprites

                                newActors =
                                    Engine.updateActor data.movingActorId
                                        (Actor.setSprites newSprites)
                                        model.actors
                            in
                            -- World change exhausted, pop it from list and continue
                            applyChangesHelp dt rest { model | actors = newActors }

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
                                            nextChanges =
                                                List.concat [ rest, room.exit actorId, room.enter actorId ]
                                                -- List.concat [ rest, room.exit actorId, room.enter actorId ]
                                        in
                                        applyChangesHelp dt
                                            nextChanges
                                            { model
                                                | viewport = newViewport
                                                , rooms = newRooms
                                                , actors = newActors
                                                , editor = Editor.logScript "Room.enter" nextChanges model.editor
                                            }

                                    Nothing ->
                                        -- Stop consuming changes and just show an error
                                        { model | pendingChanges = [ Error ("Cannot find room " ++ roomId ++ " to change to") ] }

                            Nothing ->
                                -- Stop consuming changes and just show an error
                                { model | pendingChanges = [ Error ("Door " ++ door.id ++ " is not in room") ] }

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
                        -- WorldChange exhausted, pop it from list and continue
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

                    Error _ ->
                        applyChangesHelp dt rest model

                    FxBlindsUp ->
                        { model | fx = Fx.blindsUp, pendingChanges = rest, run = False }
                        
                    FxBlindsDown ->
                        { model | fx = Fx.blindsDown, pendingChanges = rest, run = False }

            [] ->
                -- No more changes to apply
                { model | pendingChanges = [] }

    else
        model



-- updateFxHelp : (Float -> Fx) -> Float -> Float -> Fx
-- updateFxHelp tagger dt timeout =
--     let
--         remaining =
--             timeout - computer.time.delta
--     in
--     if remaining > 0 then
--         tagger remaining
--     else
--         None


toRoomPoint point viewport =
    point
        |> Geometry.toVec2
        |> Vector2.scale (1 / sceneScaling)
        |> Vector2.add (Viewport.translation viewport)


view model =
    case model of
        Playing model_ ->
            if model_.debug && model_.editing then
                editingView model_

            else
                playingView model_

        Loading message ->
            H.main_ []
                [ H.div [ A.class "loading" ] [ H.text message ]
                ]


makeConfig : Bool -> Config Msg
makeConfig toggle =
    { toggle = InspectorTogglerClicked toggle
    , download = InspectorDownloadClicked
    , add = InspectorAddClicked
    , updateString = InspectorUpdateActorString
    , updateVec2 = InspectorUpdateActorVec2
    , updateDirection = InspectorUpdateActorDirection
    , updateBool = InspectorUpdateActorBool
    }


playingView : PlayingModel -> Html Msg
playingView model =
    H.main_ []
        (consIf
            model.debug
            (Editor.view (makeConfig True) model)
            [ H.div [ A.class "room" ]
                [ sceneView model
                , hudView model
                ]
            ]
        )


editingView : PlayingModel -> Html Msg
editingView model =
    let
        newActors =
            Engine.actorsInRoom Nothing model.actors

        config =
            makeConfig False
    in
    H.main_ []
        [ Editor.view config model
        , H.div [ A.class "room" ]
            [ sceneView model

            -- , stripView model.currentVerb
            ]
        , Editor.pickerView config newActors
        ]


consIf pred x xs =
    if pred then
        x :: xs

    else
        xs


canvasOptions =
    { width = canvasWidth * sceneScaling
    , height = canvasHeight * sceneScaling
    , textures = World.textures TextureLoaded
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

        attrs =
            [ A.class "room__canvas"
            , A.tabindex 0
            , Mouse.onClick MouseClicked
            , Mouse.onWithOptions "contextmenu" mouseOptions MouseClicked
            , Mouse.onMove MouseMoved
            ]
                |> consIf model.editing (Mouse.onDown MouseButtonDown)
                |> consIf model.editing (Mouse.onUp MouseButtonUp)
    in
    H.div [ A.style "position" "relative" ]
        [ Canvas.toHtmlWith
            canvasOptions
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
                (Room.render room model.textures
                    :: renderActors model.lastFrameTime room.scaling actors model.textures
                    :: Fx.render model.fx canvasWidth canvasHeight
                    :: (if model.debug && model.editing then
                            [ renderGeometry actors model.editor
                            ]

                        else
                            []
                       )
                )
            , Canvas.group
                -- Do not move HUD with viewport
                [ Advanced.transform [ Advanced.scale sceneScaling sceneScaling ]
                , Advanced.imageSmoothing False
                ]
                [ Hud.render model ]
            ]
        , renderBalloon model
        ]


{-| Sort actors using pivot Y position leveraging the painter algo.
-}
renderActors : Posix -> Scale -> List Actor -> Dict String Texture -> Renderable
renderActors time scaling actors textures =
    actors
        |> List.filterMap
            (\actor ->
                if actor.visible then
                    let
                        p =
                            Actor.absPivot actor

                        fraction =
                            (p.y - scaling.minY) / (scaling.maxY - scaling.minY)

                        scaleFactor =
                            -- @@TODO figure out a better way
                            if actor.id == Actor.heroId then
                                Geometry.lerp scaling.minScale scaling.maxScale fraction
                                    |> clamp scaling.minScale scaling.maxScale

                            else
                                1.0
                    in
                    -- Use zOrder as multipler to move forward actor regardless of Y positiion
                    Just ( p.y * actor.zOrder, Actor.render time scaleFactor actor textures )

                else
                    Nothing
            )
        |> List.sortBy (\( y, _ ) -> y)
        |> List.map Tuple.second
        |> Canvas.group []


renderBalloon : PlayingModel -> Html Msg
renderBalloon { balloon, viewport, actors } =
    case balloon of
        Balloon data ->
            let
                actor =
                    Actor.getSafe data.actorId actors

                position =
                    -- Put balloon a bit higher than actor
                    Vector2.add actor.position (vec2 (actor.hitBox.width / 2) -8)

                actorName =
                    if actor.id == Actor.heroId then
                        ""

                    else
                        actor.name ++ ": "

                p =
                    Vector2.sub position (Viewport.translation viewport)
                        |> Vector2.scale sceneScaling
            in
            H.div
                [ A.class "balloon"
                , A.style "top" (String.fromFloat p.y ++ "px")
                , A.style "left" (String.fromFloat p.x ++ "px")
                , A.style "color" (Color.toCssString data.color)
                ]
                [ H.div [ A.class "balloon__content" ] [ H.text (actorName ++ data.text) ]
                ]

        Silent ->
            H.text ""


renderActorBalloon : Actor -> { viewport : Viewport } -> Html Msg
renderActorBalloon actor { viewport } =
    case actor.balloon of
        Balloon data ->
            let
                actorName =
                    if actor.id == Actor.heroId then
                        ""

                    else
                        actor.name ++ ": "

                color =
                    -- @@TODO use ActorDef.textColor
                    if actor.id == Actor.heroId then
                        Color.white

                    else
                        Color.yellow

                position =
                    -- Put balloon a bit higher than actor
                    Vector2.add actor.position (vec2 (actor.hitBox.width / 2) -8)

                p =
                    Vector2.sub position (Viewport.translation viewport)
                        |> Vector2.scale sceneScaling
            in
            H.div
                [ A.class "balloon"
                , A.style "top" (String.fromFloat p.y ++ "px")
                , A.style "left" (String.fromFloat p.x ++ "px")
                , A.style "color" (Color.toCssString color)
                ]
                [ H.div [ A.class "balloon__content" ] [ H.text (actorName ++ data.text) ]
                ]

        Silent ->
            H.text ""


redAlpha =
    Color.rgba (204 / 255) (0 / 255) (0 / 255) 0.33


renderGeometry : List Actor -> Editor.Model -> Renderable
renderGeometry actors editor =
    actors
        |> List.map
            (\actor ->
                let
                    rect =
                        Actor.absHitBox actor

                    hitBoxStyle =
                        if actor.visible then
                            -- Solid
                            Line.lineDash []

                        else
                            -- Dotted
                            Line.lineDash [ 1 ]

                    hitBoxColor =
                        case editor.currentActorId of
                            Just id ->
                                if actor.id == id then
                                    if Editor.dragging editor then
                                        redAlpha

                                    else
                                        Color.red

                                else
                                    Color.darkOrange

                            Nothing ->
                                Color.darkOrange
                in
                Canvas.group []
                    [ Canvas.shapes [ Settings.stroke hitBoxColor, hitBoxStyle ] [ Canvas.rect (Vector2.toPoint rect.position) rect.width rect.height ]
                    , Canvas.shapes [ Settings.stroke Color.darkBlue ] [ crossHair (Actor.absUsePosition actor) 8 8 ]
                    , Canvas.shapes [ Settings.stroke Color.darkGreen ] [ cross (Actor.absPivot actor) 6 ]
                    ]
            )
        |> Canvas.group []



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


crossHair : Vec2 -> Float -> Float -> Shape
crossHair c w h =
    Canvas.path ( c.x, c.y - h / 2 )
        [ Canvas.lineTo ( c.x, c.y + h / 2 )
        , Canvas.moveTo ( c.x - w / 2, c.y )
        , Canvas.lineTo ( c.x + w / 2, c.y )
        ]


cross : Vec2 -> Float -> Shape
cross c l =
    Canvas.path ( c.x - l / 2, c.y - l / 2 )
        [ Canvas.lineTo ( c.x + l / 2, c.y + l / 2 )
        , Canvas.moveTo ( c.x + l / 2, c.y - l / 2 )
        , Canvas.lineTo ( c.x - l / 2, c.y + l / 2 )
        ]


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
        Playing model_ ->
            Sub.batch
                [ if model_.editing then
                    -- No need to update scene on every frame when editing
                    Sub.none

                  else
                    E.onAnimationFrame AnimationFrame
                , Sub.map KeyMsg Keyboard.subscriptions
                ]

        Loading _ ->
            Sub.none


main : Program Bool Model Msg
main =
    Browser.element
        { init = init
        , view = view
        , update = update
        , subscriptions = subscriptions
        }
