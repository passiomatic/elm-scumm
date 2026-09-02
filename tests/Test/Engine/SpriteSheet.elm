module Test.Engine.SpriteSheet exposing (suite)

import Codec
import Dict
import Engine.SpriteSheet as SpriteSheet exposing (SpriteSheet)
import Expect
import Json.Decode
import Sprite exposing (Frame)
import Test exposing (Test, describe, test)
import Test.Engine.SpriteSheetFixture as SpriteSheetFixture


decode : String -> Result String SpriteSheet
decode input =
    Codec.decodeString SpriteSheet.codec input
        |> Result.mapError Json.Decode.errorToString


suite : Test
suite =
    describe "Engine.SpriteSheet"
        [ describe "codec: a small, hand-written sample" <|
            let
                sample =
                    """
                    {
                        "frames": {
                            "door_closed": {
                                "frame": {"x": 3, "y": 1475, "w": 40, "h": 82},
                                "rotated": false,
                                "trimmed": false,
                                "spriteSourceSize": {"x": 0, "y": 0, "w": 40, "h": 82},
                                "sourceSize": {"w": 40, "h": 82}
                            },
                            "door_open": {
                                "frame": {"x": 44, "y": 1475, "w": 40, "h": 82},
                                "rotated": false,
                                "trimmed": true,
                                "spriteSourceSize": {"x": 2, "y": 1, "w": 40, "h": 82},
                                "sourceSize": {"w": 44, "h": 84}
                            }
                        },
                        "meta": {
                            "app": "https://www.codeandweb.com/texturepacker",
                            "version": "1.0",
                            "image": "Bathroom.png",
                            "format": "RGBA8888",
                            "size": {"w": 100, "h": 2000},
                            "scale": "1"
                        }
                    }
                    """
            in
            [ test "decodes successfully" <|
                \_ ->
                    decode sample |> Expect.ok
            , test "image comes from meta.image, not a top-level field" <|
                \_ ->
                    decode sample
                        |> Result.map .image
                        |> Expect.equal (Ok "Bathroom.png")
            , test "each frame's nested \"frame\" rect decodes into Sprite.Frame, w/h renamed to width/height" <|
                \_ ->
                    decode sample
                        |> Result.andThen (\sheet -> SpriteSheet.frame "door_closed" sheet |> Result.fromMaybe "missing")
                        |> Expect.equal (Ok (Frame 3 1475 40 82))
            , test "an unknown frame name isn't present" <|
                \_ ->
                    decode sample
                        |> Result.map (SpriteSheet.frame "does_not_exist")
                        |> Expect.equal (Ok Nothing)
            ]
        , describe "codec: decodes the real SpriteSheets/Bank.json atlas" <|
            [ test "decodes successfully" <|
                \_ ->
                    decode SpriteSheetFixture.json |> Expect.ok
            , test "image is Bank.png" <|
                \_ ->
                    decode SpriteSheetFixture.json
                        |> Result.map .image
                        |> Expect.equal (Ok "Bank.png")
            , test "all 37 real frames are present" <|
                \_ ->
                    decode SpriteSheetFixture.json
                        |> Result.map (.frames >> Dict.size)
                        |> Expect.equal (Ok 37)
            , test "bank_clock1's real, trimmed frame rect -- the packed rect only, not sourceSize" <|
                \_ ->
                    decode SpriteSheetFixture.json
                        |> Result.andThen (\sheet -> SpriteSheet.frame "bank_clock1" sheet |> Result.fromMaybe "missing")
                        |> Expect.equal (Ok (Frame 1492 209 28 29))
            , test "the frame name Bank.json's wallClock animations actually reference is present" <|
                \_ ->
                    decode SpriteSheetFixture.json
                        |> Result.map (SpriteSheet.frame "bank_clock3" >> (/=) Nothing)
                        |> Expect.equal (Ok True)
            ]
        ]
