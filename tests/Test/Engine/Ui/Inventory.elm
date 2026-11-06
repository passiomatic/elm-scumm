module Test.Engine.Ui.Inventory exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Dict
import Engine.SpriteSheet exposing (SpriteSheet)
import Engine.Ui.Inventory as Inventory
import Expect
import Test exposing (Test, describe, test)
import Zak exposing (Value(..))


{-| A sheet with DeloresDev's real source sizes for `tasks` (29×22) and
`polaroid_camera` (28×22), plus a 1×1 dust speck (`speck_of_dust_1`).
Only `sourceSize` matters to `layout`.
-}
sheet : SpriteSheet
sheet =
    let
        frame w h =
            { frame = { x = 0, y = 0, width = w, height = h }, offset = vec2 0 0, sourceSize = vec2 w h }
    in
    { image = "Inventory.png"
    , size = vec2 29 45
    , frames =
        Dict.fromList
            [ ( "tasks", frame 29 22 )
            , ( "polaroid_camera", frame 28 22 )
            , ( "speck_of_dust_1", frame 1 1 )
            ]
    }


entry : Int -> String -> Inventory.Entry
entry id icon =
    { item = Number (toFloat id), icon = icon }


centers : List Inventory.Slot -> List ( Float, Float )
centers =
    List.map (\slot -> ( slot.center.x, slot.center.y ))


suite : Test
suite =
    describe "Engine.Ui.Inventory (the on-screen row -- a port of DeloresDev's expandInventory, in screen pixels)"
        [ describe "layout"
            [ test "first item rightmost, 10 px from the right edge, 50 px above the bottom; the next one to its left -- DeloresDev's screenshot positions (~1226 and ~1131 on a 1280x720 screen)" <|
                \_ ->
                    Inventory.layout 1280 720 sheet [ entry 1 "tasks", entry 2 "polaroid_camera" ]
                        |> centers
                        -- tasks: 1280 - 10 - 87/2; camera: 1280 - 10 - 87 - 10 - 84/2
                        |> Expect.equal [ ( 1226.5, 670 ), ( 1131, 670 ) ]
            , test "icons are drawn 3x their source size" <|
                \_ ->
                    Inventory.layout 1280 720 sheet [ entry 1 "tasks" ]
                        |> List.map (\slot -> ( slot.size.x, slot.size.y ))
                        |> Expect.equal [ ( 87, 66 ) ]
            , test "a tiny icon still takes at least 16 px of the row" <|
                \_ ->
                    Inventory.layout 1280 720 sheet [ entry 1 "speck_of_dust_1", entry 2 "tasks" ]
                        |> centers
                        -- speck: 1280 - 10 - 16/2; tasks: 1280 - 10 - 16 - 10 - 87/2
                        |> Expect.equal [ ( 1262, 670 ), ( 1200.5, 670 ) ]
            , test "an icon that wouldn't fit wraps into a new row, 70 px higher, back at the right edge" <|
                \_ ->
                    Inventory.layout 200 720 sheet [ entry 1 "tasks", entry 2 "tasks" ]
                        |> centers
                        |> Expect.equal [ ( 146.5, 670 ), ( 146.5, 600 ) ]
            , test "an icon the sheet doesn't have is skipped, leaving no gap" <|
                \_ ->
                    Inventory.layout 1280 720 sheet [ entry 1 "no_such_icon", entry 2 "tasks" ]
                        |> centers
                        |> Expect.equal [ ( 1226.5, 670 ) ]
            ]
        , describe "hitTest"
            [ test "a point on an icon finds its slot" <|
                \_ ->
                    Inventory.layout 1280 720 sheet [ entry 1 "tasks", entry 2 "polaroid_camera" ]
                        |> Inventory.hitTest (vec2 1135 660)
                        |> Maybe.map .icon
                        |> Expect.equal (Just "polaroid_camera")
            , test "a point between icons finds nothing" <|
                \_ ->
                    Inventory.layout 1280 720 sheet [ entry 1 "tasks", entry 2 "polaroid_camera" ]
                        |> Inventory.hitTest (vec2 1178 670)
                        |> Expect.equal Nothing
            , test "a tiny icon's box is 16 px each way, centered on it" <|
                \_ ->
                    let
                        slots =
                            Inventory.layout 1280 720 sheet [ entry 1 "speck_of_dust_1" ]
                    in
                    -- The speck is drawn 3x3 at (1262, 670).
                    [ vec2 1262 663, vec2 1262 677, vec2 1255 670, vec2 1262 661 ]
                        |> List.map (\point -> Inventory.hitTest point slots |> Maybe.map .icon)
                        |> Expect.equal [ Just "speck_of_dust_1", Just "speck_of_dust_1", Just "speck_of_dust_1", Nothing ]
            , test "a point above the row finds nothing" <|
                \_ ->
                    Inventory.layout 1280 720 sheet [ entry 1 "tasks" ]
                        |> Inventory.hitTest (vec2 1226 600)
                        |> Expect.equal Nothing
            ]
        ]
