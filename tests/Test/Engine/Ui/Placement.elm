module Test.Engine.Ui.Placement exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Engine.Ui.Placement as Placement
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Engine.Ui.Placement"
        [ describe "above"
            [ test "in the middle, the box is centered on the point, from the top margin down to it" <|
                \_ ->
                    Placement.above screen 10 (vec2 500 300)
                        |> Expect.equal { left = 10, top = 10, width = 980, height = 290, fromRight = False }
            , test "near the left edge, the box only spans the room on the left, and the text starts from the left" <|
                \_ ->
                    Placement.above screen 10 (vec2 100 300)
                        |> Expect.equal { left = 10, top = 10, width = 180, height = 290, fromRight = False }
            , test "near the right edge, the box only spans the room on the right, and the text starts from the right" <|
                \_ ->
                    Placement.above screen 10 (vec2 900 300)
                        |> Expect.equal { left = 810, top = 10, width = 180, height = 290, fromRight = True }
            , test "a point off screen is brought back inside the margins" <|
                \_ ->
                    Placement.above screen 10 (vec2 -50 700)
                        |> Expect.equal { left = 10, top = 10, width = 0, height = 580, fromRight = False }
            , test "a point near the top leaves the text no room above it, so it starts at the top margin" <|
                \_ ->
                    Placement.above screen 10 (vec2 500 5)
                        |> Expect.equal { left = 10, top = 10, width = 980, height = 0, fromRight = False }
            ]
        , describe "centeredOn"
            [ test "in the middle, the box is centered on the point, with no height" <|
                \_ ->
                    Placement.centeredOn screen 4 (vec2 500 280)
                        |> Expect.equal { left = 4, top = 280, width = 992, height = 0, fromRight = False }
            , test "near the left edge, the box only spans the room on the left, and the text starts from the left" <|
                \_ ->
                    Placement.centeredOn screen 4 (vec2 100 280)
                        |> Expect.equal { left = 4, top = 280, width = 192, height = 0, fromRight = False }
            , test "near the right edge, the box only spans the room on the right, and the text starts from the right" <|
                \_ ->
                    Placement.centeredOn screen 4 (vec2 900 280)
                        |> Expect.equal { left = 804, top = 280, width = 192, height = 0, fromRight = True }
            , test "a point past a side edge is brought back inside the margins" <|
                \_ ->
                    Placement.centeredOn screen 4 (vec2 1050 280)
                        |> Expect.equal { left = 996, top = 280, width = 0, height = 0, fromRight = True }
            , test "a point near or past the top isn't moved down, as DeloresDev's hover text" <|
                \_ ->
                    Placement.centeredOn screen 4 (vec2 500 -15)
                        |> Expect.equal { left = 4, top = -15, width = 992, height = 0, fromRight = False }
            ]
        ]


screen : { width : Float, height : Float }
screen =
    { width = 1000, height = 600 }
