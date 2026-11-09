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
                    fadeOut 2 SceneFx.none
                        |> amounts [ 1, 1, 5 ]
                        |> Expect.equal [ 0, 0.5, 1, 1 ]
            , test "blinds_down holds too" <|
                \_ ->
                    blindsDown 1 SceneFx.none
                        |> amounts [ 1, 10 ]
                        |> Expect.equal [ 0, 1, 1 ]
            , test "fade_in reveals a covered screen, and the effect is gone once it has" <|
                \_ ->
                    covered
                        |> fadeIn 2
                        |> steps [ 1, 1 ]
                        |> List.map SceneFx.coverAmount
                        |> Expect.equal [ 1, 0.5, 0 ]
            , test "once revealed, nothing is drawn" <|
                \_ ->
                    covered
                        |> fadeIn 1
                        |> step 1
                        |> Expect.equal SceneFx.none
            , test "a time of 0 covers and reveals at once" <|
                \_ ->
                    ( SceneFx.coverAmount (fadeOut 0 SceneFx.none), fadeIn 0 covered )
                        |> Expect.equal ( 1, SceneFx.none )
            ]
        , describe "starting from where the screen is"
            [ test "fade_in on a clear screen does nothing" <|
                \_ ->
                    fadeIn 2 SceneFx.none
                        |> Expect.equal SceneFx.none
            , test "fade_in halfway through a fade_out reveals from there, over its own time" <|
                \_ ->
                    fadeOut 2 SceneFx.none
                        |> step 1
                        |> fadeIn 1
                        |> amounts [ 0.5 ]
                        |> Expect.equal [ 0.5, 0.25 ]
            , test "fade_in right after a fade_out starts stops it" <|
                \_ ->
                    fadeOut 2 SceneFx.none
                        |> fadeIn 2
                        |> Expect.equal SceneFx.none
            , test "a fade reveals what blinds covered" <|
                \_ ->
                    blindsDown 0 SceneFx.none
                        |> fadeIn 2
                        |> amounts [ 1 ]
                        |> Expect.equal [ 1, 0.5 ]
            , test "fade_in on a clear screen leaves a flash alone" <|
                \_ ->
                    let
                        flashing =
                            SceneFx.flash Color.white 0.5
                    in
                    fadeIn 1 flashing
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
        ]


{-| A screen covered by a fade.
-}
covered : SceneFx
covered =
    fadeOut 0 SceneFx.none


{-| `Scene.fade_out`, `Scene.fade_in` and `Scene.blinds_down`'s effects.
-}
fadeOut : Float -> SceneFx -> SceneFx
fadeOut =
    SceneFx.cover SceneFx.Fade


fadeIn : Float -> SceneFx -> SceneFx
fadeIn =
    SceneFx.reveal SceneFx.Fade


blindsDown : Float -> SceneFx -> SceneFx
blindsDown =
    SceneFx.cover SceneFx.Blinds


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
