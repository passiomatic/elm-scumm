module Room exposing
    ( find
    , inventoryId
    , make
    , render
    , setArtworkUrl
    , setEnterScript
    , setExitScript
    , setWalkGraph
    )

{-| Room type helpers.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Line as Line
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Engine exposing (ActorId, Room, RoomId, Scale, WorldChange(..))
import Fx exposing (Fx(..))
import Graph exposing (Graph)
import List.Zipper as Zipper exposing (Zipper)

{-| Special room id for inventory.
-}
inventoryId =
    "$Inventory"


roomHeight : Float
roomHeight =
    192


make : RoomId -> Room
make id =
    { id = id
    , width = 320
    , height = roomHeight
    , walkGraph = Graph.empty
    , artworkUrl = ""
    , scaling = Scale 0.9 118 1.0 roomHeight
    , enter = \_ -> []
    , exit = \_ -> []
    }


setEnterScript : (ActorId -> List WorldChange) -> Room -> Room
setEnterScript fn room =
    { room | enter = fn }


setExitScript : (ActorId -> List WorldChange) -> Room -> Room
setExitScript fn room =
    { room | exit = fn }


setArtworkUrl : String -> Room -> Room
setArtworkUrl value room =
    { room | artworkUrl = value }


setWalkGraph : Graph Vec2 () -> Room -> Room
setWalkGraph value room =
    { room | walkGraph = value }


render : Room -> Dict String Texture -> Renderable
render room textures =
    case Dict.get room.artworkUrl textures of
        Just texture ->
            Canvas.group []
                [ Canvas.texture [] ( 0, 0 ) texture

                -- , renderWalkZones room
                ]

        Nothing ->
            Canvas.group []
                [ Canvas.shapes [ Settings.fill Color.purple ]
                    [ Canvas.rect ( 0, 0 ) room.width room.height
                    ]
                , renderLabel room.id
                ]



-- renderWalkZones : Room -> Renderable
-- renderWalkZones room =
--     Canvas.shapes [ Settings.stroke Color.yellow, Line.lineDash [ 1 ] ]
--         [ case room.walkZone of
--             first :: rest ->
--                 Canvas.path ( first.x, first.y )
--                     (List.append
--                         (List.map (\v -> Canvas.lineTo ( v.x, v.y )) rest)
--                         -- Close path
--                         [ Canvas.lineTo ( first.x, first.y ) ]
--                     )
--             [] ->
--                 -- Mark the entire room as walkable
--                 Canvas.rect ( 0, 0 ) room.width room.height
--         ]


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
