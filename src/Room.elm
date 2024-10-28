module Room exposing (Room, RoomID, addActor, currentRoom, get, make, render)

-- import Actor exposing (Actor)

import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
-- import Actor exposing (Actor)


type alias RoomID =
    String



-- FIXME: Should be Actor.ActorID


type alias ActorID =
    String


type alias Room =
    { id : RoomID
    , top : Float
    , left : Float
    , width : Float
    , height : Float

    -- , tags : Tags
    , actors : List ActorID
    , walkZone : List Point

    --, onEnter : ActorID -> WorldModel -> WorldModel
    --, onExit : ActorID -> WorldModel -> WorldModel
    }


make : RoomID -> Room
make id =
    { id = id
    , top = 0
    , left = 0
    , width = 0
    , height = 0
    , actors = []
    , walkZone = []

    --, onEnter : ID -> WorldModel -> WorldModel
    --, onExit : ID -> WorldModel -> WorldModel
    }


addActor : ActorID -> Room -> Room
addActor id room =
    { room | actors = id :: room.actors }

-- addActorAt: Point -> Actor -> Room 
-- addActorAt position id room = 
--     let
--         newActor = Actor.map (\data ->  {data | position = position })
--        
--     in 
--     { room | actors = id :: room.actors }

canvasHeight : Float
canvasHeight =
    756


canvasWidth : Float
canvasWidth =
    1344


render : Room -> Dict String Texture -> Renderable
render room textures =
    case Dict.get room.id textures of
        Just texture ->
            Canvas.group []
                [ Canvas.texture [] ( 0, 0 ) texture
                , renderLabel room.id
                ]

        Nothing ->
            Canvas.group []
                [ Canvas.shapes [ Settings.fill Color.purple ] [ Canvas.rect ( 0, 0 ) room.width room.height ]
                , renderLabel room.id
                ]


renderLabel : String -> Renderable
renderLabel text =
    Canvas.text
        [ Text.font { size = 12, family = "sans-serif" }
        , Settings.fill Color.white
        ]
        ( 8, canvasHeight - 12 )
        text


currentRoom : { a | rooms : Dict RoomID Room } -> Maybe Room
currentRoom { rooms } =
    Dict.get "cave-entrance" rooms


get : RoomID -> Dict ActorID Room -> Room
get id rooms =
    case Dict.get id rooms of
        Just room ->
            room

        Nothing ->
            make "$room-not-found"
