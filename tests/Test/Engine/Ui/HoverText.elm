module Test.Engine.Ui.HoverText exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Engine.Ui.HoverText as HoverText
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Engine.Ui.HoverText"
        [ describe "placement"
            [ test "in the middle, the box is centered on the mouse, 20 pixels above it" <|
                \_ ->
                    HoverText.placement 1000 (vec2 500 300)
                        |> Expect.equal { left = 4, top = 280, width = 992, fromRight = False }
            , test "near the left edge, the box only spans the room on the left, and the text starts from the left" <|
                \_ ->
                    HoverText.placement 1000 (vec2 100 300)
                        |> Expect.equal { left = 4, top = 280, width = 192, fromRight = False }
            , test "near the right edge, the box only spans the room on the right, and the text starts from the right" <|
                \_ ->
                    HoverText.placement 1000 (vec2 900 300)
                        |> Expect.equal { left = 804, top = 280, width = 192, fromRight = True }
            , test "a mouse past a side edge is brought back inside the margins" <|
                \_ ->
                    HoverText.placement 1000 (vec2 1050 300)
                        |> Expect.equal { left = 996, top = 280, width = 0, fromRight = True }
            , test "near the top, the text isn't moved down, as in DeloresDev" <|
                \_ ->
                    HoverText.placement 1000 (vec2 500 5)
                        |> Expect.equal { left = 4, top = -15, width = 992, fromRight = False }
            ]
        ]
