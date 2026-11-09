module Test.Engine.Options exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Dict
import Engine.Camera as Camera
import Engine.Game as Game exposing (Game)
import Engine.Options as Options
import Engine.Scene as Scene
import Expect
import List.Zipper as Zipper
import Test exposing (Test, describe, test)


changed : Options.Options
changed =
    { musicVolume = 0.5, effectsVolume = 0.3, textSpeed = 0.75 }


emptyGame : Game
emptyGame =
    Game.init (Zipper.fromCons Scene.void []) (Camera.init { pixelScale = 4, size = vec2 320 180 }) Dict.empty


suite : Test
suite =
    describe "Engine.Options"
        [ describe "decode"
            [ test "reads what encode wrote" <|
                \_ ->
                    Options.decode (Options.encode changed)
                        |> Expect.equal changed
            , test "a missing field is its default" <|
                \_ ->
                    Options.decode """{"effects_volume": 0.3}"""
                        |> Expect.equal { musicVolume = Options.default.musicVolume, effectsVolume = 0.3, textSpeed = Options.default.textSpeed }
            , test "a field that doesn't read is its default, and the others are kept" <|
                \_ ->
                    Options.decode """{"music_volume": "loud", "effects_volume": 0.3, "text_speed": 0.5}"""
                        |> Expect.equal { musicVolume = Options.default.musicVolume, effectsVolume = 0.3, textSpeed = 0.5 }
            , test "volumes out of range are clamped to 0 and 1" <|
                \_ ->
                    Options.decode """{"music_volume": 3, "effects_volume": -1}"""
                        |> Expect.equal { musicVolume = 1, effectsVolume = 0, textSpeed = Options.default.textSpeed }
            , test "a text speed that isn't one of the slider's is the default" <|
                \_ ->
                    Options.decode """{"text_speed": 0.6}"""
                        |> .textSpeed
                        |> Expect.equal Options.default.textSpeed
            , test "JSON that doesn't read gives the defaults" <|
                \_ ->
                    Options.decode "not json"
                        |> Expect.equal Options.default
            ]
        , describe "the game's options"
            [ test "a new game has the default options" <|
                \_ ->
                    Game.options emptyGame
                        |> Expect.equal Options.default
            , test "the options applied to the game are the ones it gives back" <|
                \_ ->
                    Game.applyOptions changed emptyGame
                        |> Game.options
                        |> Expect.equal changed
            ]
        ]
