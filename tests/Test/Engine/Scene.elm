module Test.Engine.Scene exposing (suite)

import AltMath.Vector2 exposing (Vec2)
import Codec
import Engine.Direction exposing (Direction(..))
import Engine.Scene as Scene exposing (Bounds, LayerEntry, ObjectEntry, ObjectKind(..), Scene, Walkbox)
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
                        "objects": [
                            { "name": "wallClock", "hotspot": {"min": {"x": -14, "y": -12}, "max": {"x": 13, "y": 13}}, "position": {"x": 218, "y": 149}, "usePosition": {"x": -4, "y": -79}, "useDirection": "Back" },
                            { "name": "bankRope", "prop": 1, "position": {"x": 271, "y": 120} },
                            { "name": "triggerTest", "trigger": 1, "hotspot": {"min": {"x": 127, "y": -33}, "max": {"x": 234, "y": -15}}, "position": {"x": 160, "y": 90}, "usePosition": {"x": 185, "y": -30}, "useDirection": "Front" },
                            { "name": "bankTellerSpot", "spot": 1, "position": {"x": 306, "y": 84}, "useDirection": "Front" }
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
                        |> Expect.equal (Ok [ LayerEntry "near_foreground" 1.35 -2 ])
            , test "objects: kind is derived from prop/trigger/spot presence, not decoded from one JSON key" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.map .kind)
                        |> Expect.equal (Ok [ Hotspot, Prop, Trigger, Spot ])
            , test "objects: a Hotspot entry carries every geometry field" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.head)
                        |> Expect.equal
                            (Ok
                                (Just
                                    (ObjectEntry "wallClock"
                                        Hotspot
                                        (Vec2 218 149)
                                        (Just (Vec2 -4 -79))
                                        (Just (Bounds (Vec2 -14 -12) (Vec2 13 13)))
                                        (Just Back)
                                    )
                                )
                            )
            , test "objects: a Prop entry has no usePosition/hotspot/useDirection at all, matching the verified field-shape table" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 1 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankRope" Prop (Vec2 271 120) Nothing Nothing Nothing)))
            , test "objects: a Spot entry has useDirection but no usePosition/hotspot -- not \"position-only\"" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 3 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankTellerSpot" Spot (Vec2 306 84) Nothing Nothing (Just Front))))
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
                            "objects": [],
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
        , describe "codec: decodes the real src/Game/Bank.json demo file, lights and all" <|
            [ test "decodes successfully despite lights being present and unhandled" <|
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
                                [ LayerEntry "near_foreground" 1.35 -2
                                , LayerEntry "foreground" 1.2 -1
                                , LayerEntry "sky" 0.25 2
                                , LayerEntry "hills" 0.75 1
                                ]
                            )
            , test "all 44 objects, by kind" <|
                \_ ->
                    let
                        countByKind kind objects =
                            objects |> List.filter (\o -> o.kind == kind) |> List.length
                    in
                    decode BankFixture.json
                        |> Result.map
                            (\s ->
                                { total = List.length s.objects
                                , hotspot = countByKind Hotspot s.objects
                                , prop = countByKind Prop s.objects
                                , trigger = countByKind Trigger s.objects
                                , spot = countByKind Spot s.objects
                                }
                            )
                        |> Expect.equal (Ok { total = 44, hotspot = 13, prop = 12, trigger = 1, spot = 18 })
            , test "wallClock's real geometry, end to end from the actual demo file" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (.objects >> List.filter (\o -> o.name == "wallClock"))
                        |> Expect.equal
                            (Ok
                                [ ObjectEntry "wallClock"
                                    Hotspot
                                    (Vec2 218 149)
                                    (Just (Vec2 -4 -79))
                                    (Just (Bounds (Vec2 -14 -12) (Vec2 13 13)))
                                    (Just Back)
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
