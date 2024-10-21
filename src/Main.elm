module Main exposing (main)

import Browser
import Canvas exposing (..)
import Canvas.Settings exposing (..)

import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Html as H exposing (..)
import Html.Attributes as A exposing (..)
import Html.Events.Extra.Mouse as Mouse
import World
import Actor exposing (Actor(..), Verb(..))
import Room exposing (Room)
import Geometry exposing (Rect)


type alias PlayingModel =
    { dialogue : String
    , verb : Verb
    , rooms: Dict ID Room
    , actors: Dict ID Actor 
    , textures : Dict String Texture
    , debug: Bool 
    }


type Model
    = Loading
    | Playing PlayingModel


init : () -> ( Model, Cmd Msg )
init flags =
        ( Playing
            { dialogue = "You are a (mostly) brave adventurer"
            , verb = WalkToVerb
            , rooms = Dict.empty
            , actors = Dict.empty
            , textures = Dict.empty
            , debug = True
            }
        , Cmd.none
        )


{-| We only track a single message - interacting with an entity. But you could have
other messages as well if desired.
-}
type Msg
    = VerbClicked Verb
    | TextureLoaded String (Maybe Texture)
    | Click ( Float, Float )



update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case model of
        Playing model_ ->
            playingUpdate msg model_

        Loading ->
            ( model, Cmd.none )

findActorAt: Point -> List Actor -> List Actor
findActorAt point actors = 
    List.foldl (\actor found -> 
        if Geometry.isPointInside point actor
            actor :: found
        else
            found
    )   
    []
    actors



{-| We update our game whenever the player clicks on an entity. We need to check if
any of our rules triggered, and if so, we need to apply the changes, and set the new
story text.
-}
playingUpdate : Msg -> PlayingModel -> ( Model, Cmd Msg )
playingUpdate msg model =
    case msg of
        Click point ->
            let
                actors = []

                roomPoint = Geometry.toRoomPoint point {width=canvasWidth, height=canvasHeight } 
                newModel = 
                    case findActorAt roomPoint actors of 
                        target :: _ ->
                            Actor.runVerb target model.actors

                        []->
                            model
                _ =
                    Debug.log "p"  point  
            in
            ( newModel
            , Cmd.none
            )

        VerbClicked newVerb ->
            ( Playing
                { model
                    , verb = newVerb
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
            ( Playing { model | textures = newTextures }, Cmd.none )


view model =
    case model of
        Playing model_ ->
            playingView model_

        Loading ->
            model


{-| You can build your view how ever you want, querying the world model as needed.
Here we just build a very simple example.
-}
playingView : PlayingModel -> Html Msg
playingView model =
    div [ A.class "" ]
        [ H.div [ A.class "location" ]
            [ H.div [ A.class "location__notice" ]
                [ H.text model.story ]
            , sceneView model

            -- , stripView model.verb inventory
            ]
        , H.div [ A.class "narrative-debug-bar" ] [ Debug.debugBar DebugSeachWorldModel model.world model.debugState ]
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
        maybeLocationID =
            WorldModel.getLink playerID "location" model.world
    in
    Canvas.toHtmlWith
        { width = canvasWidth
        , height = canvasHeight
        , textures = World.textures TextureLoaded
        }
        [ A.class "location__artwork", Mouse.onClick (.offsetPos >> Click) ]
        [ Room.render maybeLocationID model.textures ]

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
    Sub.none


main : Program () Model Msg
main =
    Browser.element
        { init = init
        , view = view
        , update = update
        , subscriptions = subscriptions
        }
