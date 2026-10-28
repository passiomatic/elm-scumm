module Test.Engine.Ui.SayLine exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Color
import Engine.Actor as Actor
import Engine.Motor as Motor
import Engine.Ui.SayLine as SayLine
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Engine.Ui.SayLine"
        [ test "only actors that are talking get a line" <|
            \_ ->
                SayLine.view screen
                    3
                    (vec2 0 0)
                    [ Actor.make 1000 "Delores" |> Motor.say Color.white "Hi" []
                    , Actor.make 1001 "Dave"
                    ]
                    |> List.length
                    |> Expect.equal 1
        , describe "placement"
            [ test "in the middle, the box is centered on the point, from the top margin down to it" <|
                \_ ->
                    SayLine.placement screen (vec2 500 300)
                        |> Expect.equal { left = 10, top = 10, width = 980, height = 290, fromRight = False }
            , test "near the left edge, the box only spans the room on the left, and the line starts from the left" <|
                \_ ->
                    SayLine.placement screen (vec2 100 300)
                        |> Expect.equal { left = 10, top = 10, width = 180, height = 290, fromRight = False }
            , test "near the right edge, the box only spans the room on the right, and the line starts from the right" <|
                \_ ->
                    SayLine.placement screen (vec2 900 300)
                        |> Expect.equal { left = 810, top = 10, width = 180, height = 290, fromRight = True }
            , test "a point off screen is brought back inside the margins" <|
                \_ ->
                    SayLine.placement screen (vec2 -50 700)
                        |> Expect.equal { left = 10, top = 10, width = 0, height = 580, fromRight = False }
            , test "a point near the top leaves the line no room above it, so it starts at the top margin" <|
                \_ ->
                    SayLine.placement screen (vec2 500 5)
                        |> Expect.equal { left = 10, top = 10, width = 980, height = 0, fromRight = False }
            ]
        ]


screen : { width : Float, height : Float }
screen =
    { width = 1000, height = 600 }
