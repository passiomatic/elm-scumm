module Test.Color.Extra exposing (suite)

import Color
import Color.Extra
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Color.Extra"
        [ describe "fromString -> toString round trip" <|
            [ test "an 8-digit #rrggbbaa string round-trips exactly" <|
                \_ ->
                    Color.Extra.fromString "#aabbccdd"
                        |> Color.Extra.toString
                        |> Expect.equal "#aabbccdd"
            , test "a 6-digit #rrggbb string defaults alpha to ff -- fully opaque" <|
                \_ ->
                    Color.Extra.fromString "#aabbcc"
                        |> Color.Extra.toString
                        |> Expect.equal "#aabbccff"
            , test "black stays black, alpha defaulted" <|
                \_ ->
                    Color.Extra.fromString "#000000"
                        |> Color.Extra.toString
                        |> Expect.equal "#000000ff"
            , test "fully transparent black round-trips its explicit 00 alpha, not the default" <|
                \_ ->
                    Color.Extra.fromString "#00000000"
                        |> Color.Extra.toString
                        |> Expect.equal "#00000000"
            , test "white round-trips" <|
                \_ ->
                    Color.Extra.fromString "#ffffff"
                        |> Color.Extra.toString
                        |> Expect.equal "#ffffffff"
            ]
        , describe "fromString" <|
            [ test "decodes each channel to the right component, scaled to 0-1" <|
                \_ ->
                    Color.Extra.fromString "#ff8000"
                        |> Color.toRgba
                        |> (\rgba -> ( rgba.red, rgba.blue, rgba.alpha ))
                        |> Expect.equal ( 1.0, 0.0, 1.0 )
            ]
        ]
