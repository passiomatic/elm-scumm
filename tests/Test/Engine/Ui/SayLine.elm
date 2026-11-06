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
                    [ Actor.make Actor.characterKind 1000 "Delores" |> Actor.updateCharacter (Motor.say Color.white 1 "Hi" [])
                    , Actor.make Actor.characterKind 1001 "Dave"
                    ]
                    |> List.length
                    |> Expect.equal 1
        ]


screen : { width : Float, height : Float }
screen =
    { width = 1000, height = 600 }
