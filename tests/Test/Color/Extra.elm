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
            , test "anything unparseable is black" <|
                \_ ->
                    Color.Extra.fromString "white"
                        |> Color.Extra.toString
                        |> Expect.equal "#000000ff"
            ]
        , describe "parse" <|
            [ test "an 8-digit #rrggbbaa string" <|
                \_ ->
                    Color.Extra.parse "#aabbccdd"
                        |> Maybe.map Color.Extra.toString
                        |> Expect.equal (Just "#aabbccdd")
            , test "a 6-digit #rrggbb string, alpha defaulted" <|
                \_ ->
                    Color.Extra.parse "#aabbcc"
                        |> Maybe.map Color.Extra.toString
                        |> Expect.equal (Just "#aabbccff")
            , test "upper case digits" <|
                \_ ->
                    Color.Extra.parse "#AABBCC"
                        |> Maybe.map Color.Extra.toString
                        |> Expect.equal (Just "#aabbccff")
            , test "no leading #" <|
                \_ ->
                    Color.Extra.parse "aabbcc"
                        |> Expect.equal Nothing
            , test "the wrong number of digits" <|
                \_ ->
                    Color.Extra.parse "#abc"
                        |> Expect.equal Nothing
            , test "a non-hex digit" <|
                \_ ->
                    Color.Extra.parse "#aabbcg"
                        |> Expect.equal Nothing
            ]
        ]
