module Room exposing (Room, currentRoom, get, make, render)

import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Game exposing (RoomId)


type alias ActorID =
    String


type alias Room =
    { id : RoomId
    , top : Float
    , left : Float
    , width : Float
    , height : Float

    -- , tags : Tags
    -- , actors : List ActorID
    , walkZone : List Point

    --, onEnter : ActorID -> WorldModel -> WorldModel
    --, onExit : ActorID -> WorldModel -> WorldModel
    }


make : RoomId -> Room
make id =
    { id = id
    , top = 0
    , left = 0
    , width = 0
    , height = 0
    -- , actors = []
    , walkZone = []

    --, onEnter : ID -> WorldModel -> WorldModel
    --, onExit : ID -> WorldModel -> WorldModel
    }


-- addActor : ActorID -> Room -> Room
-- addActor id room =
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


currentRoom : { a | rooms : Dict RoomId Room } -> Maybe Room
currentRoom { rooms } =
    Dict.get "cave-entrance" rooms


get : RoomId -> Dict ActorID Room -> Room
get id rooms =
    case Dict.get id rooms of
        Just room ->
            room

        Nothing ->
            make "$room-not-found"
