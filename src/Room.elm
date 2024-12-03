module Room exposing (find, inventoryId, make, render, setArtworkUrl, setEnterScript)

{-| Room type helpers.
-}

import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Game exposing (ActorId, Room, RoomId, WorldChange)
import List.Zipper as Zipper exposing (Zipper)


{-| Special room id for inventory.
-}
inventoryId =
    "$Inventory"


roomHeight : Float
roomHeight =
    180


make : RoomId -> Room
make id =
    { id = id
    , top = 0
    , left = 0
    , width = 320
    , height = roomHeight
    , walkZone = []
    , artworkUrl = ""
    , enter = \_ -> []

    -- , exit = \_ -> []
    }


setEnterScript : (ActorId -> List WorldChange) -> Room -> Room
setEnterScript fn room =
    { room | enter = fn }


setArtworkUrl : String -> Room -> Room
setArtworkUrl value room =
    { room | artworkUrl = value }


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
                [ Canvas.shapes [ Settings.fill Color.purple ]
                    [ Canvas.rect ( 0, 0 ) room.width room.height
                    ]
                , renderLabel room.id
                ]


renderLabel : String -> Renderable
renderLabel text =
    Canvas.text
        [ Text.font { size = 6, family = "system-ui, sans-serif" }
        , Settings.fill Color.darkBlue
        ]
        ( 4, roomHeight - 4 )
        text


find : RoomId -> Zipper Room -> Maybe (Zipper Room)
find id rooms =
    Zipper.findFirst (\room -> room.id == id) rooms
