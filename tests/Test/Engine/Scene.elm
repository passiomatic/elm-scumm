module Test.Engine.Scene exposing (suite)

import AltMath.Vector2 exposing (Vec2)
import Codec
import Engine.Scene as Scene exposing (Bounds, Layer, Scene, Walkbox)
import Expect
import Json.Decode
import Test exposing (Test, describe, test)
import Test.Engine.BankFixture as BankFixture


decode : String -> Result String Scene
decode input =
    Codec.decodeString Scene.codec input
        |> Result.mapError Json.Decode.errorToString


suite : Test
suite =
    describe "Engine.Scene"
        [ describe "codec: a small, hand-written sample covering every field" <|
            let
                sample =
                    """
                    {
                        "name": "Bank",
                        "background": "background",
                        "sheet": "Bank",
                        "roomScale": 4,
                        "ambientLight": "{0.631373,0.537255,0.576471,1}",
                        "layers": [
                            { "name": "near_foreground", "parallax": 1.35, "zOrder": -2 }
                        ],
                        "roomBounds": {"min": {"x": 0, "y": 0}, "max": {"x": 624, "y": 180}},
                        "roomSize": {"x": 624, "y": 180},
                        "scaling": ["1.2@0", "1.0@58", ".85@78"],
                        "walkboxes": [
                            { "polygon": "(266,75);(363,75)" }
                        ]
                    }
                    """
            in
            [ test "decodes successfully" <|
                \_ ->
                    decode sample
                        |> Expect.ok
            , test "name/background/sheet/roomScale/ambientLight" <|
                \_ ->
                    decode sample
                        |> Result.map (\s -> { name = s.name, background = s.background, sheet = s.sheet, roomScale = s.roomScale, ambientLight = s.ambientLight })
                        |> Expect.equal
                            (Ok
                                { name = "Bank"
                                , background = "background"
                                , sheet = "Bank"
                                , roomScale = 4
                                , ambientLight = "{0.631373,0.537255,0.576471,1}"
                                }
                            )
            , test "layers" <|
                \_ ->
                    decode sample
                        |> Result.map .layers
                        |> Expect.equal (Ok [ Layer "near_foreground" 1.35 -2 ])
            , test "roomBounds decodes a {min, max} pair of Vec2 objects into Bounds, not Geometry.Rect" <|
                \_ ->
                    decode sample
                        |> Result.map .roomBounds
                        |> Expect.equal (Ok (Bounds (Vec2 0 0) (Vec2 624 180)))
            , test "roomSize decodes via the same AltMath.Vector2.Extra.codec used everywhere else, no bespoke Vec2 codec needed" <|
                \_ ->
                    decode sample
                        |> Result.map .roomSize
                        |> Expect.equal (Ok (Vec2 624 180))
            , test "scaling stays a raw, unparsed list of \"scale@y\" strings" <|
                \_ ->
                    decode sample
                        |> Result.map .scaling
                        |> Expect.equal (Ok [ "1.2@0", "1.0@58", ".85@78" ])
            , test "walkboxes' polygon stays a raw, unparsed string" <|
                \_ ->
                    decode sample
                        |> Result.map .walkboxes
                        |> Expect.equal (Ok [ Walkbox "(266,75);(363,75)" ])
            ]
        , describe "codec: extra top-level fields the codec doesn't know about are simply ignored" <|
            [ test "an unknown field alongside the known ones doesn't break decoding" <|
                \_ ->
                    decode """
                        {
                            "name": "Bank",
                            "background": "background",
                            "sheet": "Bank",
                            "roomScale": 4,
                            "ambientLight": "{0,0,0,0}",
                            "layers": [],
                            "roomBounds": {"min": {"x": 0, "y": 0}, "max": {"x": 1, "y": 1}},
                            "roomSize": {"x": 1, "y": 1},
                            "scaling": [],
                            "walkboxes": [],
                            "some_field_this_codec_has_never_heard_of": { "nested": true }
                        }
                        """
                        |> Result.map .name
                        |> Expect.equal (Ok "Bank")
            ]
        , describe "codec: decodes the real src/Game/Bank.json demo file, lights/objects and all" <|
            [ test "decodes successfully despite lights/objects being present and unhandled" <|
                \_ ->
                    decode BankFixture.json
                        |> Expect.ok
            , test "name/background/sheet/roomScale" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (\s -> { name = s.name, background = s.background, sheet = s.sheet, roomScale = s.roomScale })
                        |> Expect.equal (Ok { name = "Bank", background = "background", sheet = "Bank", roomScale = 4 })
            , test "all four layers, in file order" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .layers
                        |> Expect.equal
                            (Ok
                                [ Layer "near_foreground" 1.35 -2
                                , Layer "foreground" 1.2 -1
                                , Layer "sky" 0.25 2
                                , Layer "hills" 0.75 1
                                ]
                            )
            , test "roomBounds/roomSize" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (\s -> ( s.roomBounds, s.roomSize ))
                        |> Expect.equal (Ok ( Bounds (Vec2 0 0) (Vec2 624 180), Vec2 624 180 ))
            , test "scaling: all three real breakpoints, none dropped" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .scaling
                        |> Expect.equal (Ok [ "1.2@0", "1.0@58", ".85@78" ])
            , test "all three walkboxes" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (.walkboxes >> List.length)
                        |> Expect.equal (Ok 3)
            ]
        ]
