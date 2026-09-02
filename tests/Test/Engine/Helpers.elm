module Test.Engine.Helpers exposing (suite)

import Color
import Engine.Helpers exposing (colorToString, stringToColor)
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Engine.Helpers"
        [ describe "stringToColor -> colorToString round trip" <|
            [ test "an 8-digit #rrggbbaa string round-trips exactly" <|
                \_ ->
                    stringToColor "#aabbccdd"
                        |> colorToString
                        |> Expect.equal "#aabbccdd"
            , test "a 6-digit #rrggbb string defaults alpha to ff -- fully opaque" <|
                \_ ->
                    stringToColor "#aabbcc"
                        |> colorToString
                        |> Expect.equal "#aabbccff"
            , test "black stays black, alpha defaulted" <|
                \_ ->
                    stringToColor "#000000"
                        |> colorToString
                        |> Expect.equal "#000000ff"
            , test "fully transparent black round-trips its explicit 00 alpha, not the default" <|
                \_ ->
                    stringToColor "#00000000"
                        |> colorToString
                        |> Expect.equal "#00000000"
            , test "white round-trips" <|
                \_ ->
                    stringToColor "#ffffff"
                        |> colorToString
                        |> Expect.equal "#ffffffff"
            ]
        , describe "stringToColor" <|
            [ test "decodes each channel to the right component, scaled to 0-1" <|
                \_ ->
                    stringToColor "#ff8000"
                        |> Color.toRgba
                        |> (\rgba -> ( rgba.red, rgba.blue, rgba.alpha ))
                        |> Expect.equal ( 1.0, 0.0, 1.0 )
            ]
        ]
