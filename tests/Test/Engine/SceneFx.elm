module Test.Engine.SceneFx exposing (suite)

import Color
import Engine.SceneFx as SceneFx exposing (SceneFx)
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Engine.SceneFx"
        [ describe "covers hold"
            [ test "fade_out covers the screen over its time, then stays covered" <|
                \_ ->
                    start "fade_out" 2 SceneFx.none
                        |> amounts [ 1, 1, 5 ]
                        |> Expect.equal [ 0, 0.5, 1, 1 ]
            , test "blinds_down holds too" <|
                \_ ->
                    start "blinds_down" 1 SceneFx.none
                        |> amounts [ 1, 10 ]
                        |> Expect.equal [ 0, 1, 1 ]
            , test "fade_in reveals a covered screen, and the effect is gone once it has" <|
                \_ ->
                    covered
                        |> start "fade_in" 2
                        |> steps [ 1, 1 ]
                        |> List.map SceneFx.coverAmount
                        |> Expect.equal [ 1, 0.5, 0 ]
            , test "once revealed, nothing is drawn" <|
                \_ ->
                    covered
                        |> start "fade_in" 1
                        |> step 1
                        |> Expect.equal SceneFx.none
            , test "a time of 0 covers and reveals at once" <|
                \_ ->
                    ( SceneFx.coverAmount (start "fade_out" 0 SceneFx.none), start "fade_in" 0 covered )
                        |> Expect.equal ( 1, SceneFx.none )
            ]
        , describe "starting from where the screen is"
            [ test "fade_in on a clear screen does nothing" <|
                \_ ->
                    start "fade_in" 2 SceneFx.none
                        |> Expect.equal SceneFx.none
            , test "fade_in halfway through a fade_out reveals from there, over its own time" <|
                \_ ->
                    start "fade_out" 2 SceneFx.none
                        |> step 1
                        |> start "fade_in" 1
                        |> amounts [ 0.5 ]
                        |> Expect.equal [ 0.5, 0.25 ]
            , test "fade_in right after a fade_out starts stops it" <|
                \_ ->
                    start "fade_out" 2 SceneFx.none
                        |> start "fade_in" 2
                        |> Expect.equal SceneFx.none
            , test "a fade reveals what blinds covered" <|
                \_ ->
                    start "blinds_down" 0 SceneFx.none
                        |> start "fade_in" 2
                        |> amounts [ 1 ]
                        |> Expect.equal [ 1, 0.5 ]
            , test "fade_in on a clear screen leaves a flash alone" <|
                \_ ->
                    let
                        flashing =
                            SceneFx.flash Color.white 0.5
                    in
                    start "fade_in" 1 flashing
                        |> Expect.equal flashing
            ]
        , describe "a flash"
            [ test "is gone once its time is up" <|
                \_ ->
                    SceneFx.flash Color.white 0.5
                        |> step 0.5
                        |> Expect.equal SceneFx.none
            , test "isn't a cover" <|
                \_ ->
                    SceneFx.coverAmount (SceneFx.flash Color.white 0.5)
                        |> Expect.equal 0
            ]
        , test "an unknown name is Nothing" <|
            \_ ->
                SceneFx.transition "sparkle" 1 SceneFx.none
                    |> Expect.equal Nothing
        ]


{-| A screen covered by a fade.
-}
covered : SceneFx
covered =
    start "fade_out" 0 SceneFx.none


start : String -> Float -> SceneFx -> SceneFx
start name time current =
    SceneFx.transition name time current
        |> Maybe.withDefault current


step : Float -> SceneFx -> SceneFx
step dt fx =
    (SceneFx.update dt { fx = fx }).fx


{-| `fx`, then `fx` after each of `dts`, one after the other.
-}
steps : List Float -> SceneFx -> List SceneFx
steps dts fx =
    List.foldl (\dt ( all, current ) -> ( all ++ [ step dt current ], step dt current )) ( [ fx ], fx ) dts
        |> Tuple.first


{-| How much `fx` covers, then after each of `dts`.
-}
amounts : List Float -> SceneFx -> List Float
amounts dts fx =
    steps dts fx |> List.map SceneFx.coverAmount
