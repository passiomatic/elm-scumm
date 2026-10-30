module Test.Engine.SceneText exposing (suite)

import Color
import Engine.SceneText as SceneText
import Expect
import Test exposing (Test, describe, test)


green : Maybe Color.Color
green =
    Just (Color.rgb255 0 128 0)


suite : Test
suite =
    describe "Engine.SceneText.parse"
        [ test "plain text is one piece in the text's own color" <|
            \_ ->
                SceneText.parse "Delores: Thanks"
                    |> Expect.equal (Ok [ { text = "Delores: Thanks", color = Nothing } ])
        , test "⏎ breaks the line, as a real line break does" <|
            \_ ->
                SceneText.parse "FORTRAN⏎An introduction\nby"
                    |> Expect.equal (Ok [ { text = "FORTRAN\nAn introduction\nby", color = Nothing } ])
        , test "#{rrggbb} colors what follows, up to #{}" <|
            \_ ->
                SceneText.parse "  • Story.⏎#{008000}  • Photo. ✓#{}⏎P.S."
                    |> Expect.equal
                        (Ok
                            [ { text = "  • Story.\n", color = Nothing }
                            , { text = "  • Photo. ✓", color = green }
                            , { text = "\nP.S.", color = Nothing }
                            ]
                        )
        , test "a color runs across line breaks" <|
            \_ ->
                SceneText.parse "#{008000}one⏎two#{}"
                    |> Expect.equal (Ok [ { text = "one\ntwo", color = green } ])
        , test "the hex digits can be upper case" <|
            \_ ->
                SceneText.parse "#{FFFF00}i#{}"
                    |> Expect.equal (Ok [ { text = "i", color = Just (Color.rgb255 255 255 0) } ])
        , test "a new color replaces the one before" <|
            \_ ->
                SceneText.parse "#{008000}a#{ffff00}b"
                    |> Expect.equal (Ok [ { text = "a", color = green }, { text = "b", color = Just (Color.rgb255 255 255 0) } ])
        , test "neighboring text in the same color is one piece" <|
            \_ ->
                SceneText.parse "a#{}b#{008000}#{008000}c#{}"
                    |> Expect.equal (Ok [ { text = "ab", color = Nothing }, { text = "c", color = green } ])
        , test "#{} with no color set changes nothing" <|
            \_ ->
                SceneText.parse "#{}plain"
                    |> Expect.equal (Ok [ { text = "plain", color = Nothing } ])
        , test "a # not followed by { is plain text" <|
            \_ ->
                SceneText.parse "#1 fan #"
                    |> Expect.equal (Ok [ { text = "#1 fan #", color = Nothing } ])
        , test "no text is no pieces" <|
            \_ ->
                SceneText.parse ""
                    |> Expect.equal (Ok [])
        , test "an unclosed #{ is an error" <|
            \_ ->
                SceneText.parse "#{008000 green"
                    |> Expect.err
        , test "a color that isn't six hex digits is an error" <|
            \_ ->
                List.map SceneText.parse [ "#{12345}x", "#{red}x", "#{80008000}x", "#{00800g}x" ]
                    |> List.filterMap Result.toMaybe
                    |> Expect.equal []
        , test "the error names the bad color" <|
            \_ ->
                SceneText.parse "#{red}x"
                    |> Expect.equal (Err "not a #{rrggbb} color: #{red}")
        ]
