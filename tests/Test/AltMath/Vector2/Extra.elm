module Test.AltMath.Vector2.Extra exposing (suite)

import AltMath.Vector2 exposing (vec2)
import AltMath.Vector2.Extra as Vector2
import Engine.Direction exposing (Direction(..), directions)
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "AltMath.Vector2.Extra.fromDirection -- the inverse of toDirection, backing Engine.Actor.walkForwardNative's own target computation"
        [ test "fromDirection matches toDirection's own sign convention exactly" <|
            \_ ->
                [ ( Right, vec2 1 0 )
                , ( Left, vec2 -1 0 )
                , ( Back, vec2 0 -1 )
                , ( Front, vec2 0 1 )
                ]
                    |> List.map (\( d, v ) -> Vector2.fromDirection d)
                    |> Expect.equal [ vec2 1 0, vec2 -1 0, vec2 0 -1, vec2 0 1 ]
        , test "toDirection (fromDirection d) == d for every direction -- each canonical unit vector round-trips through toDirection's own quadrant logic" <|
            \_ ->
                directions
                    |> List.map (\d -> Vector2.toDirection (Vector2.fromDirection d))
                    |> Expect.equal directions
        ]
