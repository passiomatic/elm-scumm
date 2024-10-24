module Main exposing (main)

import Actor exposing (Actor(..), ActorID, Change(..), Verb(..))
import Browser
import Browser.Events exposing (onAnimationFrameDelta)
import Canvas exposing (..)
import Canvas.Settings exposing (..)
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Geometry exposing (Rect)
import Html as H exposing (..)
import Html.Attributes as A exposing (..)
import Html.Events.Extra.Mouse as Mouse
import List.Extra as List
import Room exposing (Room, RoomID)
import World


type alias PlayingModel =
    { dialogue : String
    , verb : Verb
    , rooms : Dict RoomID Room
    , actors : Dict ActorID Actor
    , textures : Dict String Texture
    , pendingChanges : List Change

    -- TODO actorAtlas : Texture
    , currentRoomID : RoomID
    , inventory : List ActorID
    , lastDeltaTime : Float
    , lastFrameTime : Float
    , debug : Bool
    }


type Model
    = Loading
    | Playing PlayingModel


init : () -> ( Model, Cmd Msg )
init flags =
    ( Playing
        { dialogue = "You are a (mostly) brave adventurer"
        , verb = WalkTo
        , rooms = World.rooms
        , actors = World.actors
        , textures = Dict.empty
        , currentRoomID = World.startRoomID
        , inventory = []
        , pendingChanges = []
        , lastDeltaTime = 0
        , lastFrameTime = 0
        , debug = True
        }
    , Cmd.none
    )


{-| We only track a single message - interacting with an entity. But you could have
other messages as well if desired.
-}
type Msg
    = VerbClicked Verb
    | AnimationFrame Float
    | TextureLoaded String (Maybe Texture)
    | Click ( Float, Float )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case model of
        Playing model_ ->
            let
                ( newModel, newMsg ) =
                    playingUpdate msg model_
            in
            ( Playing newModel, newMsg )

        Loading ->
            ( model, Cmd.none )


playingUpdate : Msg -> PlayingModel -> ( PlayingModel, Cmd Msg )
playingUpdate msg model =
    case msg of
        AnimationFrame delta ->
            ( { model | lastDeltaTime = delta / 1000, lastFrameTime = model.lastFrameTime + delta }
            , Cmd.none
            )

        Click point ->
            let
                room =
                    Room.currentRoom model
                        |> Maybe.withDefault (Room.make "**error**")

                roomActors =
                    Actor.getMany room.actors model.actors

                roomPoint =
                    point

                -- Geometry.toRoomPoint point { width = canvasWidth, height = canvasHeight }
                changes =
                    Debug.log "changes"
                        (case Actor.findAt roomPoint roomActors of
                            target :: _ ->
                                Actor.runVerb model.verb room (Debug.log "target" target) model

                            [] ->
                                []
                        )

                -- _ =
                --     Debug.log "click position" point
            in
            ( applyChanges changes model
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


applyChanges : List Change -> PlayingModel -> PlayingModel
applyChanges changes model =
    List.foldl
        (\change newModel ->
            case change of
                ActorSay id text ->
                    doSay id text newModel 

                ActorPickUp targetId ->
                    doPickUp targetId newModel

                ActorWalkTo id position ->
                    doWalkTo id position newModel
                    
                _ ->
                    newModel
        )
        model
        changes

doWalkTo actorId targetPosition newModel = 
    -- Actor.position 
    -- targetPosition
    -- Vector Actor.position  - targetPosition
    -- Check if we are there already 
    -- Actor.move 
    newModel

doSay: ActorID -> String -> PlayingModel -> PlayingModel
doSay _ text model = 
    { model | dialogue = text }

doPickUp: ActorID -> PlayingModel -> PlayingModel
doPickUp targetId model =
    let
        newRooms =
            Dict.update model.currentRoomID
                (\maybeRoom -> Maybe.map (\room -> { room | actors = List.remove targetId room.actors }) maybeRoom)
                model.rooms
    in
    { model
        | inventory = targetId :: model.inventory
        , rooms = newRooms
    }


view model =
    case model of
        Playing model_ ->
            playingView model_

        Loading ->
            H.div [] [ H.text "Loading..." ]


{-| You can build your view how ever you want, querying the world model as needed.
Here we just build a very simple example.
-}
playingView : PlayingModel -> Html Msg
playingView model =
    div [ A.class "" ]
        [ H.div [ A.class "location" ]
            [ H.div [ A.class "location__notice" ]
                [ H.text model.dialogue ]
            , sceneView model

            -- , stripView model.verb inventory
            ]
        ]


canvasHeight : number
canvasHeight =
    756


canvasWidth : number
canvasWidth =
    1344


sceneView : PlayingModel -> Html Msg
sceneView model =
    let
        maybeRoom =
            Room.currentRoom model
    in
    case maybeRoom of
        Just room ->
            let
                roomActors =
                    Actor.getMany room.actors model.actors

                maybeActorAtlas =
                    Dict.get World.itemsAtlas model.textures
            in
            Canvas.toHtmlWith
                { width = canvasWidth
                , height = canvasHeight
                , textures = World.textures TextureLoaded
                }
                [ A.class "location__artwork", Mouse.onClick (.offsetPos >> Click) ]
                (Room.render room model.textures :: renderActors roomActors maybeActorAtlas)

        Nothing ->
            H.div [] [ H.text ("Room ID not found " ++ World.startRoomID) ]


renderActors : List Actor -> Maybe Texture -> List Renderable
renderActors actors atlas =
    List.map
        (\actor ->
            Actor.render actor atlas
        )
        actors



-- verbs =
--     [ ( Walk, "walk.png", "Walk To" )
--     , ( Look, "look.png", "Look At" )
--     , ( Use, "use.png", "Use/Grab" )
--     , ( Talk, "talk.png", "Talk To" )
--     ]
-- stripView verb inventory =
--     H.div
--         [ A.class "strip"
--         ]
--         (List.concat
--             [ verbsView verb
--             , inventoryView inventory
--             ]
--         )
-- verbsView current =
--     List.map
--         (\( tagger, icon, label ) ->
--             H.button
--                 [ A.type_ "button"
--                 , A.classList
--                     [ ( "strip__verb", True )
--                     , ( "current", tagger == current )
--                     ]
--                 , onClick <| VerbClicked tagger
--                 ]
--                 [ H.img [ A.src ("art/ui/" ++ icon), A.width 80, A.height 80, A.alt "" ] [], H.text label ]
--         )
--         verbs
-- inventoryView inventory =
--     List.map
--         (\( id, item ) ->
--             H.button
--                 [ A.type_ "button"
--                 , A.class "strip__item"
--                 , E.onClick <| InteractWith id
--                 ]
--                 [ H.text item.name ]
--         )
--         inventory


subscriptions : Model -> Sub Msg
subscriptions _ =
    onAnimationFrameDelta AnimationFrame


main : Program () Model Msg
main =
    Browser.element
        { init = init
        , view = view
        , update = update
        , subscriptions = subscriptions
        }
