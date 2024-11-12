module Room exposing (Room, find, inventoryId, make, render, setArtworkUrl)

import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Game exposing (ActorId, RoomId)
import List.Zipper as Zipper exposing (Zipper)


inventoryId =
    "$inventory"


type alias Room =
    { id : RoomId
    , top : Float
    , left : Float
    , width : Float
    , height : Float
    , walkZone : List Point
    , artworkUrl : String

    --, onEnter : ActorId -> WorldModel -> WorldModel
    --, onExit : ActorId -> WorldModel -> WorldModel
    }


make : RoomId -> Room
make id =
    { id = id
    , top = 0
    , left = 0
    , width = 0
    , height = 0
    , walkZone = []
    , artworkUrl = ""

    --, onEnter : ID -> WorldModel -> WorldModel
    --, onExit : ID -> WorldModel -> WorldModel
    }


setArtworkUrl : String -> Room -> Room
setArtworkUrl value room =
    { room | artworkUrl = value }


canvasHeight : Float
canvasHeight =
    756


canvasWidth : Float
canvasWidth =
    1344


render : Room -> Dict String Texture -> Renderable
render room textures =
    case Dict.get room.artworkUrl textures of
        Just texture ->
            Canvas.group []
                [ Canvas.texture [] ( 0, 0 ) texture

                -- , renderLabel room.id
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



-- find : RoomId -> Zipper Room -> Maybe Room
-- find id rooms =
--     Zipper.findFirst (\room -> room.id == id) rooms
--         |> Maybe.map (\zipper -> Zipper.current zipper)


find : RoomId -> Zipper Room -> Maybe (Zipper Room)
find id rooms =
    Zipper.findFirst (\room -> room.id == id) rooms



-- |> Maybe.map (\zipper -> Zipper.current zipper)
