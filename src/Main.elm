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
import File.Download as Download
import Game exposing (Actor, ActorId, Room, RoomId, Verb(..), WorldChange(..))
import Geometry exposing (Rect)
import Html as H exposing (..)
import Html.Attributes as A exposing (..)
import Html.Events.Extra.Mouse as Mouse exposing (Button(..), Event, EventOptions)
import Http
import Hud
import Inspector exposing (Config, Drag(..), InspectorModel)
import Keyboard exposing (Key(..))
import List.Extra as List
import List.Zipper as Zipper exposing (Zipper)
import Room
import SaveGame exposing (SaveGame)
import Sprite
import Time exposing (Posix)
import Verb
import Viewport exposing (Viewport)
import World



-- gameFontFamily =
--     "Invasion, system-ui, sans-serif"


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
    , textures : Dict String Texture
    , pendingChanges : List WorldChange
    , lastFrameTime : Posix
    , viewport : Viewport
    , debug : Bool
    , editing : Bool
    , inspector : InspectorModel
    , pressedKeys : List Key
    , sceneScaling : Float
    , hud : Rect
    }


type Balloon
    = Balloon Vec2 Color String
    | Silent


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
    , textures = Dict.empty
    , pendingChanges = World.startupScript
    , lastFrameTime = Time.millisToPosix 0
    , viewport = Viewport.init canvasWidth canvasHeight canvasWidth canvasHeight
    , debug = True
    , editing = False
    , inspector = Inspector.initModel
    , pressedKeys = []
    , sceneScaling = 4
    , hud = Hud.init canvasWidth canvasHeight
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
      -- | InventoryClicked ActorId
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
                    updateActor actorId
                        (setter newValue)
                        model.actors
            in
            ( { model | actors = newActors }, Cmd.none )

        InspectorUpdateActorDirection setter actorId newValue ->
            let
                newActors =
                    updateActor actorId
                        (setter newValue)
                        model.actors
            in
            ( { model | actors = newActors }, Cmd.none )

        InspectorUpdateActorVec2 setter actorId newValue ->
            let
                newActors =
                    updateActor actorId
                        (setter newValue)
                        model.actors
            in
            ( { model | actors = newActors }, Cmd.none )

        InspectorUpdateActorString setter actorId newValue ->
            let
                newActors =
                    updateActor actorId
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

                hitBox =
                    Rect Vector2.zero 20 20

                newActors =
                    updateActor newActorId
                        (Actor.setRoom room.id >> Actor.setPosition position >> Actor.setHitBox hitBox)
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
                    roomActors (Just room.id) model.actors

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
                    ( { model | inspector = Inspector.setDrag (Dragging target.id offset) model.inspector }
                    , Cmd.none
                    )

                [] ->
                    ( model
                    , Cmd.none
                    )

        MouseButtonUp _ ->
            -- Stop dragging actor
            ( { model | inspector = Inspector.setDrag None model.inspector }
            , Cmd.none
            )

        MouseMoved event ->
            let
                roomPoint =
                    toRoomPoint event.offsetPos model.viewport
            in
            case model.inspector.drag of
                Dragging actorId offset ->
                    let
                        newPosition =
                            Vector2.sub roomPoint offset
                                |> Vector2.round_

                        newActors =
                            updateActor actorId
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
                    roomActors (Just room.id) model.actors

                roomPoint =
                    toRoomPoint event.offsetPos model.viewport
            in
            -- Select actor on inspector
            case Actor.findAt roomPoint roomActors_ of
                target :: _ ->
                    ( { model | inspector = Inspector.setActor (Just target.id) model.inspector }
                    , Cmd.none
                    )

                [] ->
                    ( { model | inspector = Inspector.setActor Nothing model.inspector }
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
            ( Loading ("Oops! Error loading game data in " ++ initUrl), Cmd.none )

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

                newModel =
                    applyChanges dt model
                        |> Viewport.update dt
            in
            ( { newModel | lastFrameTime = time }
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
                        inventory model.actors

                    else
                        roomActors (Just room.id) model.actors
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
                        ( True, roomActors (Just Room.inventoryId) model.actors )

                    else
                        ( False, roomActors (Just room.id) model.actors )
            in
            case Actor.findAt roomPoint foundActors of
                target :: _ ->
                    -- Found a clicked actor
                    let
                        verb =
                            if event.button == SecondButton then
                                target.defaultVerb

                            else
                                model.currentVerb

                        changes =
                            Actor.runScript verb target model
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
                        ( { model
                            | pendingChanges = changes
                            , inspector = Inspector.logScript ("Actor." ++ Verb.name verb) changes model.inspector
                          }
                        , Cmd.none
                        )

                [] ->
                    -- Clicked on room instead
                    let
                        changes =
                            [ StartActorWalkTo Actor.heroId roomPoint
                            ]
                    in
                    --
                    ( { model
                        | pendingChanges = changes
                      }
                    , Cmd.none
                    )

        -- InventoryClicked actorId ->
        --     case Actor.get actorId model.actors of
        --         Just actor ->
        --             if model.currentVerb == Use then
        --                 -- Trigger Use X with...
        --                 let
        --                     newVerb =
        --                         UseWith actorId
        --                 in
        --                 ( { model
        --                     | currentVerb = newVerb
        --                     , verbLine = Verb.line newVerb model.actors
        --                   }
        --                 , Cmd.none
        --                 )
        --             else
        --                 let
        --                     changes =
        --                         Actor.runScript model.currentVerb actor model
        --                 in
        --                 ( { model
        --                     | pendingChanges = changes
        --                     , inspector = Inspector.logScript ("Actor." ++ Verb.name model.currentVerb) changes model.inspector
        --                   }
        --                 , Cmd.none
        --                 )
        --         Nothing ->
        --             ( model
        --             , Cmd.none
        --             )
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


applyChanges : Float -> PlayingModel -> PlayingModel
applyChanges dt model =
    applyChangesHelp dt model.pendingChanges model


applyChangesHelp : Float -> List WorldChange -> PlayingModel -> PlayingModel
applyChangesHelp dt changes model =
    case changes of
        change :: rest ->
            case change of
                ActorSay actorId text timeout ->
                    -- Timeout expired?
                    if timeout > 0 then
                        let
                            newChanges =
                                ActorSay actorId text (timeout - dt) :: rest

                            actor =
                                Actor.getSafe actorId model.actors

                            position =
                                -- Put balloon a bit higher than actor
                                Vector2.add actor.position (vec2 (actor.hitBox.width / 2) -8)

                            color =
                                -- @@TODO use ActorDef.textColor
                                if actorId == Actor.heroId then
                                    Color.white

                                else
                                    Color.yellow
                        in
                        { model | balloon = Balloon position color text, pendingChanges = newChanges }

                    else
                        -- WorldChange exhausted, pop it from list and continue
                        applyChangesHelp dt rest { model | balloon = Silent }

                ActorPickUp itemId ->
                    let
                        newActors =
                            updateActor itemId
                                (\a ->
                                    let
                                        itemsCount =
                                            inventory model.actors
                                                |> List.length

                                        newPosition =
                                            Hud.nextItemPosition model.hud itemsCount
                                    in
                                    -- Set actor position so we mantain insert order
                                    --   and we can keep clicking on it on inventory too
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
                            updateActor data.movingActorId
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
                                updateActor data.movingActorId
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
                                updateActor data.movingActorId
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
                                            updateActor actorId (Actor.placeIntoRoom door.usePosition (Direction.opposite door.useDirection) roomId) model.actors

                                        -- Queue changes in room "enter" script
                                        nextChanges =
                                            List.concat [ rest, room.enter actorId ]
                                    in
                                    applyChangesHelp dt
                                        nextChanges
                                        { model
                                            | viewport = newViewport
                                            , rooms = newRooms
                                            , actors = newActors
                                            , inspector = Inspector.logScript "Room.enter" nextChanges model.inspector
                                        }

                                Nothing ->
                                    Debug.log ("cannot find room " ++ roomId) { model | pendingChanges = [] }

                        Nothing ->
                            -- Stop consuming changes
                            Debug.log "door with no room" { model | pendingChanges = [] }

                ActorSetSprite actorId spriteIndex ->
                    let
                        newActors =
                            updateActor actorId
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
                            updateActor actorId fn model.actors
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
                        -- WorldChange exhausted, pop it from list and continue
                        applyChangesHelp dt rest model

                ActorSetDirection actorId direction ->
                    let
                        newActors =
                            updateActor actorId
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
                    -- World change exhausted, pop it from list and continue
                    applyChangesHelp dt rest { model | actors = newActors }

        -- _ ->
        --     Debug.log "**Unhandled world change**" model
        [] ->
            { model | pendingChanges = [] }


updateActor : ActorId -> (Actor -> Actor) -> Dict ActorId Actor -> Dict ActorId Actor
updateActor actorId fn actors =
    Dict.update actorId
        (\maybeActor -> Maybe.map fn maybeActor)
        actors



-- doPickUp : ActorId -> PlayingModel -> PlayingModel
-- doPickUp targetId model =
--     let
--         -- TODO Use updateActor
--         newActors =
--             Dict.update targetId
--                 (\maybeActor -> Maybe.map (\actor -> Actor.setRoom Room.inventoryId actor) maybeActor)
--                 model.actors
--     in
--     { model
--         | actors = newActors
--     }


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
            (Inspector.view (makeConfig True) model)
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
            roomActors Nothing model.actors

        config =
            makeConfig False
    in
    H.main_ []
        [ Inspector.view config model
        , H.div [ A.class "room" ]
            [ sceneView model

            -- , stripView model.currentVerb
            ]
        , Inspector.pickerView config newActors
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
            roomActors (Just room.id) model.actors

        items =
            roomActors (Just Room.inventoryId) model.actors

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
                    :: renderActors model.lastFrameTime actors model.textures
                    :: (if model.debug && model.editing then
                            [ renderGeometry actors model.inspector.currentActorId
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
                [ Hud.render model.hud items model.textures ]
            ]
        , renderBalloon model.balloon model.viewport
        ]


roomActors : Maybe RoomId -> Dict ActorId Actor -> List Actor
roomActors maybeId actors =
    Dict.filter
        (\_ actor ->
            actor.roomId == maybeId
        )
        actors
        |> Dict.values


inventory : Dict ActorId Actor -> List Actor
inventory actors =
    roomActors (Just Room.inventoryId) actors


{-| Sort actors using pivot Y position leveraging the painter algo.
-}
renderActors : Posix -> List Actor -> Dict String Texture -> Renderable
renderActors time actors textures =
    actors
        |> List.filterMap
            (\actor ->
                if actor.visible then
                    let
                        p =
                            Actor.absPivot actor
                    in
                    Just ( p.y, Actor.render time actor textures )

                else
                    Nothing
            )
        |> List.sortBy (\( y, _ ) -> y)
        |> List.map Tuple.second
        |> Canvas.group []



-- renderBalloon : Balloon -> Renderable
-- renderBalloon balloon =
--     case balloon of
--         Balloon position color text ->
--             Canvas.group []
--                 [ -- Fake shadow
--                   Canvas.text
--                     [ Text.font { size = 6, family = gameFontFamily }
--                     -- , Text.align Text.Center
--                     , Settings.fill Color.black
--                     ]
--                     (Vector2.add position (vec2 0.5 0.5) |> Vector2.toPoint)
--                     text
--                 -- Actual text
--                 , Canvas.text
--                     [ Text.font { size = 6, family = gameFontFamily }
--                     -- , Text.align Text.Center
--                     , Settings.fill color
--                     ]
--                     (Vector2.toPoint position)
--                     text
--                 ]
--         Silent ->
--             -- @@TODO Avoid this call
--             Canvas.text
--                 []
--                 ( 0, 0 )
--                 ""


renderBalloon : Balloon -> Viewport -> Html Msg
renderBalloon balloon viewport =
    case balloon of
        Balloon position color text ->
            let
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
                [ H.div [ A.class "balloon__content" ] [ H.text text ]
                ]

        Silent ->
            H.text ""


renderGeometry : List Actor -> Maybe ActorId -> Renderable
renderGeometry actors maybeId =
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
                        case maybeId of
                            Just id ->
                                if actor.id == id then
                                    Color.red

                                else
                                    Color.darkOrange

                            Nothing ->
                                Color.darkOrange
                in
                Canvas.group []
                    [ Canvas.shapes [ Settings.stroke hitBoxColor, hitBoxStyle ] [ Canvas.rect (Vector2.toPoint rect.position) rect.width rect.height ]
                    , Canvas.shapes [ Settings.stroke Color.darkBlue ] [ crossHair actor.usePosition 8 8 ]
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
    -- let
    --     items =
    --         roomActors (Just Room.inventoryId) model.actors
    -- in
    H.div
        [ A.class ""
        ]
        [ H.div [ A.class "verb-line" ] [ H.text model.verbLine ]
        , H.div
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



-- inventoryView actors =
--     List.map
--         (\a ->
--             H.button
--                 [ A.type_ "button"
--                 , Mouse.onClick (\_ -> InventoryClicked a.id)
--                 ]
--                 []
--         )
--         actors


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
