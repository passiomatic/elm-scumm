module Room exposing (Room, make, render, currentRoom)

import Canvas exposing (Point, Renderable)
import Canvas.Settings exposing (..)
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)


type alias RoomID =
    String


type alias Room =
    { id : RoomID
    , top : Float
    , left : Float
    , width : Float
    , height : Float

    -- , tags : Tags
    , actors : List String
    , walkZone : List Point

    --, onEnter : ID -> WorldModel -> WorldModel
    --, onExit : ID -> WorldModel -> WorldModel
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
                [ Canvas.shapes [ fill Color.purple ] [ Canvas.rect ( 0, 0 ) room.width room.height ]
                , renderLabel room.id
                ]



-- Nothing ->
--     Canvas.shapes [ fill Color.purple ] [ Canvas.rect ( 0, 0 ) canvasWidth canvasHeight ]


renderLabel : String -> Renderable
renderLabel text =
    Canvas.text
        [ Text.font { size = 12, family = "sans-serif" }
        , Canvas.Settings.fill Color.white
        ]
        ( 8, canvasHeight - 12 )
        text


currentRoom : { a | rooms : Dict RoomID Room } -> Maybe Room
currentRoom { rooms } =
    Dict.get "cave-entrance" rooms
