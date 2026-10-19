module Test.Engine.Curve exposing (suite)

import Ease
import Engine.Curve as Curve exposing (Curve(..))
import Expect
import Test exposing (Test, describe, test)


curves : List Curve
curves =
    [ Linear, EaseIn, EaseOut, EaseInOut ]


suite : Test
suite =
    describe "Engine.Curve"
        [ test "each curve's name reads back as the same curve" <|
            \_ ->
                List.map (Curve.toName >> Curve.fromName) curves
                    |> Expect.equal (List.map Just curves)
        , test "the names are the ones Game/Helpers.zak's constants hold" <|
            \_ ->
                List.map Curve.toName curves
                    |> Expect.equal [ "linear", "ease_in", "ease_out", "ease_inout" ]
        , test "any other name is no curve" <|
            \_ ->
                List.map Curve.fromName [ "EASE_IN", "slow_ease_in", "" ]
                    |> Expect.equal [ Nothing, Nothing, Nothing ]
        , test "every curve starts at 0 and ends at 1" <|
            \_ ->
                List.map (\curve -> ( Curve.ease curve 0, Curve.ease curve 1 )) curves
                    |> Expect.equal (List.repeat 4 ( 0, 1 ))
        , test "progress outside 0 to 1 is clamped" <|
            \_ ->
                List.map (\curve -> ( Curve.ease curve -0.5, Curve.ease curve 1.5 )) curves
                    |> Expect.equal (List.repeat 4 ( 0, 1 ))
        , test "each curve is TWP's quartic shape, from the easing package" <|
            \_ ->
                let
                    samples =
                        [ 0.1, 0.25, 0.5, 0.75, 0.9 ]
                in
                List.map (\curve -> List.map (Curve.ease curve) samples) curves
                    |> Expect.equal
                        [ List.map Ease.linear samples
                        , List.map Ease.inQuart samples
                        , List.map Ease.outQuart samples
                        , List.map Ease.inOutQuart samples
                        ]
        , test "ease in is slow to start and ease out slow to end: at a quarter of the time" <|
            \_ ->
                ( Curve.ease EaseIn 0.25, Curve.ease EaseOut 0.25 )
                    |> Expect.equal ( 0.25 ^ 4, 1 - 0.75 ^ 4 )
        ]
