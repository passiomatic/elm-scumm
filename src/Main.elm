module Main exposing (main)

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Browser
import Browser.Events as E
import Camera exposing (Camera)
import Canvas exposing (..)
import Canvas.Settings as Setting exposing (..)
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
import Html.Events.Extra.Mouse as Mouse exposing (Event)
import Http exposing (Part)
import Inspector exposing (Drag(..), InspectorModel)
import Keyboard exposing (Key(..))
import List.Extra as List
import List.Zipper as Zipper exposing (Zipper)
import Room
import SaveGame exposing (SaveGame)
import Sprite
import Time exposing (Posix)
import Verb
import World


type alias PlayingModel =
    { dialogue : String
    , verb : Verb
    , verbLine : String
    , rooms : Zipper Room
    , actors : Dict ActorId Actor
    , textures : Dict String Texture
    , pendingChanges : List WorldChange
    , lastFrameTime : Posix
    , camera : Camera
    , debug : Bool
    , editing : Bool
    , inspector : InspectorModel
    , pressedKeys : List Key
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
    { dialogue = "..."
    , verb = Walk
    , verbLine = ""
    , rooms = World.rooms
    , actors = Dict.empty
    , textures = Dict.empty
    , pendingChanges = [ ChangeRoom Actor.heroId "Door" ]
    , lastFrameTime = Time.millisToPosix 0
    , camera = Camera.init Vector2.zero
    , debug = True
    , editing = False
    , inspector = Inspector.initModel
    , pressedKeys = []
    }


type Msg
    = VerbClicked Verb
    | InspectorTogglerClicked Bool
    | InspectorDownloadClicked
    | AnimationFrame Posix
    | TextureLoaded String (Maybe Texture)
    | MouseClicked Event
    | MouseMoved Event
    | MouseDown Event
    | MouseUp Event
    | KeyMsg Keyboard.Msg
    | InventoryClicked ActorId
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


updateCamera : Float -> PlayingModel -> PlayingModel
updateCamera dt model =
    case Actor.get Actor.heroId model.actors of
        Just actor ->
            let
                room =
                    Zipper.current model.rooms

                cameraConfig =
                    { viewportWidth = canvasWidth
                    , viewportHeight = canvasHeight
                    , maxWidth = room.width
                    , maxHeight = room.height
                    }
            in
            { model
                | camera = Camera.follow cameraConfig dt (Actor.absPivot actor) model.camera
            }

        Nothing ->
            -- Do not move camera at all
            model


editingUpdate : Msg -> PlayingModel -> ( PlayingModel, Cmd Msg )
editingUpdate msg model =
    case msg of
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

        MouseDown event ->
            let
                room =
                    Zipper.current model.rooms

                roomActors_ =
                    roomActors room.id model.actors

                roomPoint =
                    Tuple.mapBoth (\x -> x / sceneScaling) (\y -> y / sceneScaling) event.offsetPos
                        |> Geometry.toVec2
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

        MouseUp _ ->
            -- Stop dragging actor
            ( { model | inspector = Inspector.setDrag None model.inspector }
            , Cmd.none
            )

        MouseMoved event ->
            let
                roomPoint =
                    toRoomVec2 event.offsetPos
            in
            case model.inspector.drag of
                Dragging actorId offset ->
                    let
                        newActors =
                            updateActor actorId
                                (Actor.setPosition (Vector2.sub roomPoint offset))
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
                    roomActors room.id model.actors

                roomPoint =
                    Tuple.mapBoth (\x -> x / sceneScaling) (\y -> y / sceneScaling) event.offsetPos
                        |> Geometry.toVec2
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


toRoomVec2 : Point -> Vec2
toRoomVec2 point =
    Tuple.mapBoth (\x -> x / sceneScaling) (\y -> y / sceneScaling) point
        |> Geometry.toVec2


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
            let
                _ =
                    Debug.log "Error loading game data" e
            in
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
                dt =
                    toFloat (Time.posixToMillis time - Time.posixToMillis model.lastFrameTime) / 1000

                newModel =
                    applyChanges dt model
                        |> updateCamera dt
            in
            ( { newModel | lastFrameTime = time }
            , Cmd.none
            )

        MouseMoved event ->
            let
                room =
                    Zipper.current model.rooms

                actors =
                    roomActors room.id model.actors

                roomPoint =
                    Tuple.mapBoth (\x -> x / sceneScaling) (\y -> y / sceneScaling) event.offsetPos
                        |> Geometry.toVec2
            in
            case Actor.findAt roomPoint actors of
                target :: _ ->
                    -- Found an actor under the cursor
                    ( { model
                        | verbLine = Verb.label model.verb ++ " " ++ target.name
                      }
                    , Cmd.none
                    )

                [] ->
                    ( { model | verbLine = Verb.label model.verb }
                    , Cmd.none
                    )

        MouseClicked event ->
            let
                room =
                    Zipper.current model.rooms

                actors =
                    roomActors room.id model.actors

                roomPoint =
                    Tuple.mapBoth (\x -> x / sceneScaling) (\y -> y / sceneScaling) event.offsetPos
                        |> Geometry.toVec2
            in
            case Actor.findAt roomPoint actors of
                target :: _ ->
                    -- Found a clicked actor
                    let
                        changes =
                            Actor.runScript model.verb target model
                    in
                    ( { model
                        | pendingChanges = changes
                        , inspector = Inspector.setLastVerb model.verb changes model.inspector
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

        InventoryClicked actorId ->
            case Actor.get actorId model.actors of
                Just actor ->
                    let
                        changes =
                            Actor.runScript model.verb actor model
                    in
                    ( { model
                        | pendingChanges = changes

                        --, inspector = Inspector.setLastVerb model.verb changes model.inspector
                      }
                    , Cmd.none
                    )

                Nothing ->
                    ( model
                    , Cmd.none
                    )

        VerbClicked newVerb ->
            ( { model
                | verb = newVerb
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
                            Debug.log ("Cannot find texture " ++ name) model.textures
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
                ActorSay id text timeout ->
                    -- Timeout expired?
                    if timeout > 0 then
                        let
                            newChanges =
                                ActorSay id text (timeout - dt) :: rest
                        in
                        doSay id text { model | pendingChanges = newChanges }

                    else
                        -- WorldChange exhausted, pop it from list and continue
                        applyChangesHelp dt rest { model | dialogue = "..." }

                ActorPickUp id ->
                    applyChangesHelp dt rest (doPickUp id model)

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
                                        newCamera =
                                            Actor.getSafe actorId model.actors
                                                |> Actor.absPivot

                                        newActors =
                                            updateActor actorId (Actor.placeIntoRoom door.usePosition (Direction.opposite door.useDirection) roomId) model.actors
                                    in
                                    applyChangesHelp dt rest { model | rooms = newRooms, actors = newActors, camera = newCamera }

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


doSay : ActorId -> String -> PlayingModel -> PlayingModel
doSay _ text model =
    { model | dialogue = text }


doPickUp : ActorId -> PlayingModel -> PlayingModel
doPickUp targetId model =
    let
        -- TODO Use updateActor
        newActors =
            Dict.update targetId
                (\maybeActor -> Maybe.map (\actor -> Actor.setRoom Room.inventoryId actor) maybeActor)
                model.actors
    in
    { model
        | actors = newActors
    }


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


playingView : PlayingModel -> Html Msg
playingView model =
    let
        config =
            { toggle = InspectorTogglerClicked True
            , download = InspectorDownloadClicked
            }
    in
    H.main_ []
        (consIf
            model.debug
            (Inspector.view model config)
            [ H.div [ A.class "room" ]
                [ H.div [ A.class "say-line" ]
                    [ H.text model.dialogue
                    ]
                , sceneView model
                , hudView model
                ]
            ]
        )


editingView : PlayingModel -> Html Msg
editingView model =
    let
        config =
            { toggle = InspectorTogglerClicked False
            , download = InspectorDownloadClicked
            }
    in
    H.main_ []
        [ Inspector.view model config
        , H.div [ A.class "room" ]
            [ H.div [ A.class "say-line" ]
                [ H.text "..."
                ]
            , sceneView model

            -- , stripView model.verb
            ]
        ]


consIf pred x xs =
    if pred then
        x :: xs

    else
        xs


canvasWidth : number
canvasWidth =
    -- 16:9 ratio
    228


canvasHeight : number
canvasHeight =
    128


sceneScaling =
    4



-- renderSettings =
--     [ Advanced.transform [ Advanced.scale sceneScaling sceneScaling ], Advanced.imageSmoothing False ]


canvasOptions =
    { width = canvasWidth * sceneScaling
    , height = canvasHeight * sceneScaling
    , textures = World.textures TextureLoaded
    }


sceneView : PlayingModel -> Html Msg
sceneView model =
    let
        room =
            Zipper.current model.rooms

        actors =
            roomActors room.id model.actors

        cameraConfig =
            { viewportWidth = canvasWidth
            , viewportHeight = canvasHeight
            , maxWidth = room.width
            , maxHeight = room.height
            }

        cameraTranslation =
            Camera.translation cameraConfig model.camera
    in
    Canvas.toHtmlWith
        canvasOptions
        [ A.class "room__canvas"

        -- @@TODO Activate down and up events only when editing
        , Mouse.onClick MouseClicked
        , Mouse.onMove MouseMoved
        , Mouse.onDown MouseDown
        , Mouse.onUp MouseUp
        ]
        [ Canvas.group
            -- renderSettings
            [ Advanced.transform
                [ Advanced.translate cameraTranslation.x cameraTranslation.y
                , Advanced.scale sceneScaling sceneScaling
                ]
            , Advanced.imageSmoothing False
            ]
            (Room.render room model.textures
                :: renderActors model.lastFrameTime actors model.textures
                :: (if model.editing then
                        [ renderGeometry actors model.inspector.currentActorId
                        , renderCamera model.camera
                        ]

                    else
                        []
                   )
            )
        ]


roomActors : RoomId -> Dict ActorId Actor -> List Actor
roomActors roomId actors =
    Dict.filter
        (\_ actor ->
            case actor.roomId of
                Just id ->
                    id == roomId

                Nothing ->
                    False
        )
        actors
        |> Dict.values


{-| Sort actors using pivot Y position - the greater the Y the closest to camera they will appear.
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
                            -- . . . .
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
                    [ Canvas.shapes [ Setting.stroke hitBoxColor, hitBoxStyle ] [ Canvas.rect (Vector2.toPoint rect.position) rect.width rect.height ]
                    , Canvas.shapes [ Setting.stroke Color.darkBlue ] [ crossHair actor.usePosition 8 8 ]
                    , Canvas.shapes [ Setting.stroke Color.darkGreen ] [ cross (Actor.absPivot actor) 6 ]
                    ]
            )
        |> Canvas.group []


renderCamera : Camera -> Renderable
renderCamera c =
    let
        r =
            6
    in
    Canvas.shapes [ Setting.stroke Color.darkOrange ]
        [ Canvas.path ( c.x, c.y - r / 2 )
            [ Canvas.lineTo ( c.x, c.y + r / 2 )
            , Canvas.moveTo ( c.x - r / 2, c.y )
            , Canvas.lineTo ( c.x + r / 2, c.y )
            ]
        , Canvas.circle ( c.x, c.y ) r
        ]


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
    let
        items =
            roomActors Room.inventoryId model.actors
    in
    H.div
        [ A.class ""
        ]
        [ H.div [ A.class "verb-line" ] [ H.text model.verbLine ]
        , H.div
            [ A.class "hud"
            ]
            [ H.div [ A.class "hud__verbs" ] (verbsView model.verb)
            , H.div [ A.class "hud__inventory" ] (inventoryView items)
            ]
        ]


verbs =
    [ Walk
    , Look
    , Use
    , PickUp
    , Open
    , Close
    , Talk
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
                [ H.text (Verb.label tagger) ]
        )
        verbs


inventoryView actors =
    List.map
        (\a ->
            let
                ( x, y ) =
                    Sprite.inventoryIconOffset a.sprites
            in
            H.button
                [ A.type_ "button"
                , Mouse.onClick (\_ -> InventoryClicked a.id)
                , A.style "background-position" (String.fromFloat x ++ "px " ++ String.fromFloat (-1 * y) ++ "px")
                ]
                []
        )
        actors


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
