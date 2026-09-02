module Test.Engine.Scene exposing (suite)

import AltMath.Vector2 exposing (Vec2)
import Codec
import Color
import Dict
import Engine.Animation exposing (Animation)
import Engine.Direction exposing (Direction(..))
import Engine.Helpers
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (Bounds, LayerEntry, ObjectEntry, ObjectKind(..), Scene, Walkbox)
import Expect
import Json.Decode
import Test exposing (Test, describe, test)
import Test.Engine.BankFixture as BankFixture
import Zak.Interpreter as I
import Zak.Runtime exposing (State, Value)


decode : String -> Result String Scene
decode input =
    Codec.decodeString Scene.codec input
        |> Result.mapError Json.Decode.errorToString


{-| Runs `source` against a fresh world seeded with `Engine.Natives.natives`
— the same helper `Test.Engine.Load` uses, needed here too since
`Scene.bind` reads a `define_scene`-returned `( Value, State )` pair,
not a decoded JSON string.
-}
runWorld : String -> ( Value, State )
runWorld source =
    let
        ( env, state1 ) =
            I.initialWorld Natives.natives
    in
    case I.runIncremental env state1 source of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


{-| A minimal `Scene` with only `objects` set to something interesting —
every other field is a throwaway placeholder, since `bind` never
reads them.
-}
sceneStub : List ObjectEntry -> Scene
sceneStub objects =
    { name = "Bank"
    , background = "background"
    , sheet = "Bank"
    , roomScale = 4
    , ambientLight = Color.rgba 0 0 0 0
    , layers = []
    , objects = objects
    , roomBounds = Bounds (Vec2 0 0) (Vec2 1 1)
    , roomSize = Vec2 1 1
    , scaling = []
    , walkboxes = []
    }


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
                        "ambientLight": "#a18993ff",
                        "layers": [
                            { "name": "near_foreground", "parallax": 1.35, "zOrder": -2 }
                        ],
                        "objects": [
                            { "name": "wallClock", "kind": "Default", "hotspot": {"min": {"x": -14, "y": -12}, "max": {"x": 13, "y": 13}}, "position": {"x": 218, "y": 149}, "usePosition": {"x": -4, "y": -79}, "useDirection": "Back", "animations": [{"name": "closed", "frames": ["bank_clock3", "bank_clock2", "bank_clock1"]}, {"name": "open", "frames": ["bank_clock1", "bank_clock2", "bank_clock3"]}] },
                            { "name": "bankRope", "kind": "Prop", "position": {"x": 271, "y": 120} },
                            { "name": "triggerTest", "kind": "Trigger", "hotspot": {"min": {"x": 127, "y": -33}, "max": {"x": 234, "y": -15}}, "position": {"x": 160, "y": 90}, "usePosition": {"x": 185, "y": -30}, "useDirection": "Front" },
                            { "name": "bankTellerSpot", "kind": "Spot", "position": {"x": 306, "y": 84}, "useDirection": "Front" }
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
                                , ambientLight = Engine.Helpers.stringToColor "#a18993ff"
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
                        |> Expect.equal (Ok [ Default, Prop, Trigger, Spot ])
            , test "objects: a Default entry carries every geometry field" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.head)
                        |> Expect.equal
                            (Ok
                                (Just
                                    (ObjectEntry "wallClock"
                                        Default
                                        (Vec2 218 149)
                                        (Just (Vec2 -4 -79))
                                        (Just (Bounds (Vec2 -14 -12) (Vec2 13 13)))
                                        (Just Back)
                                        [ Animation "Bank" "closed" Nothing Nothing [ "bank_clock3", "bank_clock2", "bank_clock1" ] []
                                        , Animation "Bank" "open" Nothing Nothing [ "bank_clock1", "bank_clock2", "bank_clock3" ] []
                                        ]
                                    )
                                )
                            )
            , test "objects: a Prop entry has no usePosition/hotspot/useDirection at all, matching the verified field-shape table" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 1 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankRope" Prop (Vec2 271 120) Nothing Nothing Nothing [])))
            , test "objects: a Spot entry has useDirection but no usePosition/hotspot -- not \"position-only\"" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 3 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankTellerSpot" Spot (Vec2 306 84) Nothing Nothing (Just Front) [])))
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
                            "ambientLight": "#00000000",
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
            , test "ambientLight decodes the real file's #rrggbbaa hex into a real Color" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .ambientLight
                        |> Expect.equal (Ok (Engine.Helpers.stringToColor "#a18993ff"))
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
                                , default = countByKind Default s.objects
                                , prop = countByKind Prop s.objects
                                , trigger = countByKind Trigger s.objects
                                , spot = countByKind Spot s.objects
                                }
                            )
                        |> Expect.equal (Ok { total = 44, default = 13, prop = 12, trigger = 1, spot = 18 })
            , test "wallClock's real geometry, end to end from the actual demo file" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (.objects >> List.filter (\o -> o.name == "wallClock"))
                        |> Expect.equal
                            (Ok
                                [ ObjectEntry "wallClock"
                                    Default
                                    (Vec2 218 149)
                                    (Just (Vec2 -4 -79))
                                    (Just (Bounds (Vec2 -14 -12) (Vec2 13 13)))
                                    (Just Back)
                                    [ Animation "Bank" "closed" Nothing Nothing [ "bank_clock3", "bank_clock2", "bank_clock1" ] []
                                    , Animation "Bank" "open" Nothing Nothing [ "bank_clock1", "bank_clock2", "bank_clock3" ] []
                                    ]
                                ]
                            )
            , test "18 of 44 objects have real animations, 28 animation entries total" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (\s ->
                                { objectsWithAnimations = s.objects |> List.filter (\o -> not (List.isEmpty o.animations)) |> List.length
                                , totalAnimationEntries = s.objects |> List.concatMap .animations |> List.length
                                }
                            )
                        |> Expect.equal (Ok { objectsWithAnimations = 18, totalAnimationEntries = 28 })
            , test "flyerHolder's \"gone\" animation has an explicit empty frame list, not dropped" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (.objects
                                >> List.filter (\o -> o.name == "flyerHolder")
                                >> List.concatMap .animations
                                >> List.map .name
                            )
                        |> Expect.equal (Ok [ "full", "gone" ])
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
        , describe "bind" <|
            let
                wallClockGeometry =
                    ObjectEntry "wallClock" Default (Vec2 218 149) (Just (Vec2 -4 -79)) (Just (Bounds (Vec2 -14 -12) (Vec2 13 13))) (Just Back) []

                bankTellerGeometry =
                    ObjectEntry "bankTeller" Default (Vec2 100 100) Nothing Nothing Nothing []

                scene =
                    sceneStub [ wallClockGeometry, bankTellerGeometry ]

                ( sceneValue, state ) =
                    runWorld
                        """
                        return define_scene("Bank", {
                            music_pool = "bank_music",
                            wallClock = { verb_lookat = function(self): return 1 end },
                            ghostProp = { foo = 1 }
                        })
                        """

                bound =
                    Scene.bind scene state sceneValue
            in
            [ test "a Zak-declared field matching a wimpy object by name gets its real geometry attached" <|
                \_ ->
                    Dict.get "wallClock" bound
                        |> Maybe.map .geometry
                        |> Expect.equal (Just (Just wallClockGeometry))
            , test "a wimpy-only object never declared in the script produces no entry at all" <|
                \_ ->
                    Dict.get "bankTeller" bound
                        |> Expect.equal Nothing
            , test "a Zak-declared field with no wimpy match still produces an entry, with no geometry -- not silently dropped" <|
                \_ ->
                    Dict.get "ghostProp" bound
                        |> Maybe.map .geometry
                        |> Expect.equal (Just Nothing)
            , test "a plain scalar/function field is scene-level behavior, not an object -- left alone" <|
                \_ ->
                    Dict.get "music_pool" bound
                        |> Expect.equal Nothing
            , test "the id field define_scene stamps on every record isn't treated as an object either" <|
                \_ ->
                    Dict.get "id" bound
                        |> Expect.equal Nothing
            ]
        ]
