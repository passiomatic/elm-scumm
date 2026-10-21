module Test.Engine.Scene exposing (suite)

import AltMath.Vector2 exposing (Vec2)
import Color
import Color.Extra
import Codec
import Dict
import Engine exposing (WorldChange(..))
import List.Zipper as Zipper
import Engine.Actor as EngineActor
import Engine.Animation exposing (Animation, Content(..))
import Engine.Direction exposing (Direction(..))
import Engine.Script.System as ScriptSystem
import Engine.Pathfinding as Pathfinding
import Engine.Scene as Scene exposing (LayerEntry, ObjectEntry, ObjectKind(..), Scene)
import Engine.Sound as Sound
import Engine.Walkbox exposing (Walkbox)
import Engine.Rect as Rect exposing (Rect)
import Expect
import Json.Decode
import Json.Encode
import Set
import Test exposing (Test, describe, test)
import Test.Engine.BankFixture as BankFixture
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.HostEffects exposing (hostEffects)
import WebGL
import Zak exposing (Error, Problem(..), Value(..), World)
import Engine.Script exposing (Game)
import Engine.Script.Actor as ScriptActor


{-| A scene using every key the scene files have, written exactly as the
encoder writes it (`JSON.stringify`, 4-space indent, the files' own key
order) -- so encoding it after decoding must give back the same string.
-}
roundTripSample : String
roundTripSample =
    """{
    "ambientLight": "#6097b2ff",
    "background": [
        "background_left",
        "background_right"
    ],
    "name": "Sample",
    "pixelScale": 3,
    "sheet": "Sample",
    "layers": [
        {
            "name": [
                "sky"
            ],
            "parallax": 0.5,
            "zOrder": 2
        }
    ],
    "lights": [
        {
            "id": 0,
            "position": {
                "x": 10,
                "y": 20
            },
            "color": "#fff5a8ff",
            "innerRadius": 0,
            "outerRadius": 40,
            "flicker": {
                "color": "#ffab32ff",
                "rate": 0.5
            }
        },
        {
            "id": 1,
            "position": {
                "x": 30,
                "y": 40
            },
            "color": "#d4d487ff",
            "innerRadius": 10,
            "outerRadius": 60,
            "clipping": {
                "x": -5,
                "y": -5,
                "width": 10,
                "height": 10
            }
        }
    ],
    "objects": [
        {
            "layer": 2,
            "name": "star",
            "kind": "Prop",
            "zOrder": 108,
            "animations": [
                {
                    "layer": 2,
                    "name": "default",
                    "frames": [
                        "astar_blue"
                    ]
                }
            ],
            "position": {
                "x": 124,
                "y": 24
            }
        },
        {
            "name": "door",
            "kind": "Default",
            "useDirection": "Back",
            "usedir2": "Left",
            "zOrder": 90,
            "animations": [
                {
                    "name": "gone",
                    "frames": []
                },
                {
                    "loop": 1,
                    "name": "open",
                    "frames": [
                        "door1",
                        "door2"
                    ]
                }
            ],
            "hotspot": {
                "x": -14,
                "y": -12,
                "width": 27,
                "height": 25
            },
            "position": {
                "x": 218,
                "y": 149
            },
            "usePosition": {
                "x": -4,
                "y": -79
            },
            "usepos2": [
                9,
                -90
            ]
        },
        {
            "name": "spot",
            "kind": "Spot",
            "useDirection": "Front",
            "position": {
                "x": 306,
                "y": 84
            }
        }
    ],
    "size": {
        "x": 2600,
        "y": 240
    },
    "scaling": [
        {
            "scaling": [
                "1.0@151",
                "0.8@140"
            ]
        },
        {
            "trigger": "scalingPark",
            "scaling": [
                "1.0@151",
                "0.7@140"
            ]
        }
    ],
    "walkboxes": [
        {
            "polygon": [
                {
                    "x": 0,
                    "y": 0
                },
                {
                    "x": 10,
                    "y": 0
                },
                {
                    "x": 10,
                    "y": 10
                }
            ]
        },
        {
            "name": "backroom",
            "polygon": [
                {
                    "x": 20,
                    "y": 0
                },
                {
                    "x": 30,
                    "y": 0
                },
                {
                    "x": 30,
                    "y": 10
                }
            ]
        }
    ]
}"""


decode : String -> Result String Scene
decode input =
    Codec.decodeString Scene.codec input
        |> Result.mapError Json.Decode.errorToString


{-| A fresh world seeded with `Engine.Script.System.natives` (`_create_actor`/
`_register_global`, needed by `define_scene`'s own Zak body),
`Engine.Actor.natives` (`say_line`, so an `enter`/`exit` body can actually
queue an effect), and `Engine.Scene.natives` (`Scene.enter_from`/
`Scene.current`/`Scene.transition`, the natives actually under test
below) -- used by the `runEnter`/`runExit` tests below. `define_scene`/`define_object` themselves
are real Zak source now (`Game/SystemHelpers.zak`), imported here via
`DefineHelpersFixture`'s hand-synced mirror (`elm-test` can't fetch the
real file the way `Main.elm` does).
-}
runWithState : String -> ( Value, World Game )
runWithState source =
    case runWithStateResult source of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


{-| Same seeded world as `runWithState`, but surfaces a failing script's
own `Error` instead of crashing the test suite via `Debug.todo` -- needed
by the `Scene.enter_from`/`Scene.transition` tests below, which assert
on real `Problem` cases (`UndefinedName`/`TypeError`/`Problem`/
`WrongArgCount`), not just the happy path `runWithState` itself covers.
-}
runWithStateResult : String -> Result Problem ( Value, World Game )
runWithStateResult source =
    let
        state0 =
            (Zak.init DefineHelpersFixture.emptyGame (ScriptSystem.natives ++ ScriptActor.natives ++ Scene.natives ++ Sound.natives) |> DefineHelpersFixture.seedScenes)

        state1 =
            DefineHelpersFixture.loadHelpers state0
    in
    Zak.run source state1 |> Result.mapError Zak.errorProblem


suite : Test
suite =
    describe "Engine.Scene"
        [ describe "engine ids (numbers; characters from 1000, scene objects from 3000, scenes in their own namespace)" <|
            [ test "the id ranges tell a character from a scene object" <|
                \_ ->
                    ( ( Engine.isCharacter 1000, Engine.isCharacter 2999, Engine.isCharacter 3000 )
                    , ( Engine.isObject 3000, Engine.isObject 1000 )
                    )
                        |> Expect.equal ( ( True, True, False ), ( True, False ) )
            , test "a scene's objects are numbered from the given id, in file order, in that scene, keeping their names" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (\bank ->
                                let
                                    ( actors, nextId ) =
                                        EngineActor.objectActors 3000 { bank | id = 2 }

                                    first =
                                        List.head bank.objects |> Maybe.map .name
                                in
                                ( nextId - 3000 == List.length bank.objects
                                , Dict.get 3000 actors |> Maybe.map .name
                                , List.all (\actor -> actor.sceneId == Just 2) (Dict.values actors)
                                )
                                    |> Expect.equal ( True, first, True )
                            )
                        |> Result.withDefault (Expect.fail "BankFixture failed to decode")
            , test "an object starts on its default animation, or shows nothing without one (no first-animation fallback)" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (\bank ->
                                let
                                    ( actors, _ ) =
                                        EngineActor.objectActors 3000 { bank | id = 2 }

                                    showing name =
                                        Dict.values actors
                                            |> List.filter (\actor -> actor.name == name)
                                            |> List.map (.animation >> Maybe.map .name)
                                in
                                ( showing "bankRope", showing "wallClock" )
                                    |> Expect.equal ( [ Just "default" ], [ Nothing ] )
                            )
                        |> Result.withDefault (Expect.fail "BankFixture failed to decode")
            , test "the same names in two scenes get distinct ids" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (\bank ->
                                let
                                    ( first, next ) =
                                        EngineActor.objectActors 3000 { bank | id = 1 }

                                    ( second, _ ) =
                                        EngineActor.objectActors next { bank | id = 2 }
                                in
                                Dict.size (Dict.union first second) |> Expect.equal (2 * List.length bank.objects)
                            )
                        |> Result.withDefault (Expect.fail "BankFixture failed to decode")
            , test "Scene.find finds a scene by its id, not its name" <|
                \_ ->
                    let
                        diner =
                            Scene.make "Diner"

                        bank =
                            Scene.make "Bank"
                    in
                    Zipper.fromCons { diner | id = 3 } [ { bank | id = 2 } ]
                        |> Scene.find 2
                        |> Maybe.map (Zipper.current >> .name)
                        |> Expect.equal (Just "Bank")
            ]
        , describe "codec: a small, hand-written sample covering every field" <|
            let
                sample =
                    """
                    {
                        "name": "Bank",
                        "background": ["background"],
                        "sheet": "Bank",
                        "pixelScale": 4,
                        "ambientLight": "#a18993ff",
                        "layers": [
                            { "name": ["near_foreground"], "parallax": 1.35, "zOrder": -2 }
                        ],
                        "objects": [
                            { "name": "wallClock", "kind": "Default", "hotspot": {"x": -14, "y": -12, "width": 27, "height": 25}, "position": {"x": 218, "y": 149}, "usePosition": {"x": -4, "y": -79}, "useDirection": "Back", "zOrder": 142, "animations": [{"name": "closed", "frames": ["bank_clock3", "bank_clock2", "bank_clock1"]}, {"name": "open", "frames": ["bank_clock1", "bank_clock2", "bank_clock3"]}] },
                            { "name": "bankRope", "kind": "Prop", "position": {"x": 271, "y": 120}, "zOrder": 62 },
                            { "name": "triggerTest", "kind": "Trigger", "hotspot": {"x": 127, "y": -33, "width": 107, "height": 18}, "position": {"x": 160, "y": 90}, "usePosition": {"x": 185, "y": -30}, "useDirection": "Front", "zOrder": 90 },
                            { "name": "bankTellerSpot", "kind": "Spot", "position": {"x": 306, "y": 84}, "useDirection": "Front" }
                        ],
                        "size": {"x": 624, "y": 180},
                        "scaling": ["1.2@0", "1.0@58", ".85@78"],
                        "walkboxes": [
                            { "polygon": [{"x": 266, "y": 75}, {"x": 363, "y": 75}] }
                        ]
                    }
                    """
            in
            [ test "decodes successfully" <|
                \_ ->
                    decode sample
                        |> Expect.ok
            , test "name/background/sheet/pixelScale/ambientLight" <|
                \_ ->
                    decode sample
                        |> Result.map (\s -> { name = s.name, background = s.background, sheet = s.sheet, pixelScale = s.pixelScale, ambientLight = s.lighting.ambient })
                        |> Expect.equal
                            (Ok
                                { name = "Bank"
                                , background = [ "background" ]
                                , sheet = "Bank"
                                , pixelScale = 4
                                , ambientLight = Color.Extra.fromString "#a18993ff"
                                }
                            )
            , test "layers: a plain-number parallax pans sideways only, (p, 1), as TWP reads it" <|
                \_ ->
                    decode sample
                        |> Result.map .layers
                        |> Expect.equal (Ok [ LayerEntry [ "near_foreground" ] (Vec2 1.35 1) -2 ])
            , test "layers: an { x, y } parallax sets both axes (CityHall's, BookStore's)" <|
                \_ ->
                    decode (String.replace "\"parallax\": 1.35" "\"parallax\": {\"x\": 1.35, \"y\": 1.2}" sample)
                        |> Result.map .layers
                        |> Expect.equal (Ok [ LayerEntry [ "near_foreground" ] (Vec2 1.35 1.2) -2 ])
            , test "layers: a parallax is written back as it was read, a number or { x, y }" <|
                \_ ->
                    let
                        withPair =
                            String.replace "\"parallax\": 1.35" "\"parallax\": {\"x\": 1.35, \"y\": 1.35}" sample

                        roundTrip source =
                            decode source
                                |> Result.map (Codec.encodeToValue Scene.codec >> Json.Decode.decodeValue (Json.Decode.at [ "layers" ] (Json.Decode.index 0 (Json.Decode.field "parallax" Json.Decode.value))))
                                |> Result.map (Result.map (Json.Encode.encode 0))
                    in
                    ( roundTrip sample, roundTrip withPair )
                        |> Expect.equal ( Ok (Ok "1.35"), Ok (Ok "{\"x\":1.35,\"y\":1.35}") )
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
                                        (Just (Rect -14 -12 27 25))
                                        (Just Back)
                                        (Just 142)
                                        [ Animation "closed" Nothing Nothing False (Frames [ "bank_clock3", "bank_clock2", "bank_clock1" ]) Nothing []
                                        , Animation "open" Nothing Nothing False (Frames [ "bank_clock1", "bank_clock2", "bank_clock3" ]) Nothing []
                                        ]
                                        Nothing
                                        Nothing
                                        Nothing
                                    )
                                )
                            )
            , test "objects: a Prop entry has no usePosition/hotspot/useDirection at all, matching the verified field-shape table" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 1 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankRope" Prop (Vec2 271 120) Nothing Nothing Nothing (Just 62) [] Nothing Nothing Nothing)))
            , test "objects: a Spot entry has useDirection but no usePosition/hotspot -- not \"position-only\", and no zOrder either, matching Spot's own \"no rendering at all\"" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 3 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankTellerSpot" Spot (Vec2 306 84) Nothing Nothing (Just Front) Nothing [] Nothing Nothing Nothing)))
            , test "size decodes via the same AltMath.Vector2.Extra.codec used everywhere else, no bespoke Vec2 codec needed" <|
                \_ ->
                    decode sample
                        |> Result.map .size
                        |> Expect.equal (Ok (Vec2 624 180))
            , test "scaling stays a raw, unparsed list of \"scale@y\" strings" <|
                \_ ->
                    decode sample
                        |> Result.map .scaling
                        |> Expect.equal (Ok [ "1.2@0", "1.0@58", ".85@78" ])
            , test "walkboxes' polygon decodes as a list of points" <|
                \_ ->
                    decode sample
                        |> Result.map .walkboxes
                        |> Expect.equal (Ok [ Walkbox Nothing [ Vec2 266 75, Vec2 363 75 ] ])
            ]
        , describe "codec: encoding an unedited scene gives back the same JSON (what Scene Studio's download relies on)" <|
            [ test "every key survives, in the same order and format" <|
                \_ ->
                    decode roundTripSample
                        |> Result.map (Codec.encodeToString 4 Scene.codec)
                        |> Expect.equal (Ok roundTripSample)
            , test "a flat scaling list stays flat" <|
                \_ ->
                    decode roundTripSample
                        |> Result.map (\scene -> { scene | scalingTriggers = [] } |> Codec.encodeToValue Scene.codec)
                        |> Result.andThen (Json.Decode.decodeValue (Json.Decode.field "scaling" (Json.Decode.list Json.Decode.string)) >> Result.mapError Json.Decode.errorToString)
                        |> Expect.equal (Ok [ "1.0@151", "0.8@140" ])
            ]
        , describe "codec: scaling also comes in MainStreet.json's per-trigger-region shape (a list of objects, not strings) -- decoded and kept, though the game only uses the scene's own curve" <|
            let
                minimalSceneWith scalingJson =
                    """
                    {
                        "name": "MainStreet",
                        "background": [],
                        "sheet": "MainStreet",
                        "pixelScale": 4,
                        "ambientLight": "#00000000",
                        "layers": [],
                        "objects": [],
                        "size": {"x": 3050, "y": 240},
                        "scaling": """ ++ scalingJson ++ """,
                        "walkboxes": []
                    }
                    """
            in
            [ test "the existing flat shape still decodes exactly as before (no regression)" <|
                \_ ->
                    decode (minimalSceneWith """["1.0@151", "0.83@139"]""")
                        |> Result.map .scaling
                        |> Expect.equal (Ok [ "1.0@151", "0.83@139" ])
            , test "a real MainStreet-shaped list of objects falls back to the first entry's own nested scaling list" <|
                \_ ->
                    decode
                        (minimalSceneWith
                            """
                            [
                                {"scaling": ["1.0@89", "0.8@100", "0.60@110"]},
                                {"trigger": "scalingParkLeft", "scaling": ["1.0@89", "0.7@100", "0.60@110"]},
                                {"trigger": "scalingBank", "scaling": ["1.0@89", ".80@118"]}
                            ]
                            """
                        )
                        |> Result.map .scaling
                        |> Expect.equal (Ok [ "1.0@89", "0.8@100", "0.60@110" ])
            , test "the entries with a trigger become scalingTriggers, in order" <|
                \_ ->
                    decode
                        (minimalSceneWith
                            """
                            [
                                {"scaling": ["1.0@89"]},
                                {"trigger": "scalingParkLeft", "scaling": ["0.7@100"]},
                                {"trigger": "scalingBank", "scaling": [".80@118"]}
                            ]
                            """
                        )
                        |> Result.map .scalingTriggers
                        |> Expect.equal
                            (Ok
                                [ { trigger = "scalingParkLeft", scaling = [ "0.7@100" ] }
                                , { trigger = "scalingBank", scaling = [ ".80@118" ] }
                                ]
                            )
            ]
        , describe "codec: extra top-level fields the codec doesn't know about are simply ignored" <|
            [ test "an unknown field alongside the known ones doesn't break decoding" <|
                \_ ->
                    decode """
                        {
                            "name": "Bank",
                            "background": ["background"],
                            "sheet": "Bank",
                            "pixelScale": 4,
                            "ambientLight": "#00000000",
                            "layers": [],
                            "objects": [],
                            "size": {"x": 1, "y": 1},
                            "scaling": [],
                            "walkboxes": [],
                            "some_field_this_codec_has_never_heard_of": { "nested": true }
                        }
                        """
                        |> Result.map .name
                        |> Expect.equal (Ok "Bank")
            ]
        , describe "codec: lights (real converted values -- Diner 2 has clipping, AStreet 0 is a trashcan fire with flicker; plus an innerRadius-0 light, which 3 real DeloresDev lights have but none of our 4 scenes)" <|
            let
                withLights lightsJson =
                    """
                    { "name": "Test", "background": [], "sheet": "Test", "pixelScale": 1,
                      "ambientLight": "#ffffffff", "layers": [], "objects": [],
                      "size": {"x": 320, "y": 180}, "scaling": [], "walkboxes": []
                    """
                        ++ lightsJson
                        ++ "}"

                sample =
                    withLights
                        """
                        , "lights": [
                            { "id": 2, "position": {"x": 268, "y": 88}, "color": "#94f4d8", "innerRadius": 42, "outerRadius": 44,
                              "clipping": {"x": -34, "y": -15, "width": 77, "height": 32} },
                            { "id": 0, "position": {"x": 1599, "y": 104}, "color": "#fff5a8", "innerRadius": 81, "outerRadius": 151,
                              "flicker": {"color": "#ffab32", "rate": 0.0105} },
                            { "id": 1, "position": {"x": 10, "y": 20}, "color": "#ffffff", "innerRadius": 0, "outerRadius": 50 }
                        ]
                        """

                lightAt index =
                    decode sample |> Result.map (.lighting >> .lights >> List.drop index >> List.head)
            in
            [ test "a clipped light decodes its pos-relative rect, and no flicker" <|
                \_ ->
                    lightAt 0
                        |> Expect.equal
                            (Ok
                                (Just
                                    { id = 2
                                    , position = Vec2 268 88
                                    , color = Color.Extra.fromString "#94f4d8"
                                    , innerRadius = 42
                                    , outerRadius = 44
                                    , flicker = Nothing
                                    , clipping = Just (Rect -34 -15 77 32)
                                    , on = True
                                    }
                                )
                            )
            , test "a flickering light decodes its second color and rate, and no clipping" <|
                \_ ->
                    lightAt 1
                        |> Result.map (Maybe.map (\light -> ( light.flicker, light.clipping )))
                        |> Expect.equal
                            (Ok (Just ( Just { color = Color.Extra.fromString "#ffab32", rate = 0.0105 }, Nothing )))
            , test "innerRadius 0 is accepted" <|
                \_ ->
                    lightAt 2
                        |> Result.map (Maybe.map .innerRadius)
                        |> Expect.equal (Ok (Just 0))
            , test "a scene with no lights key decodes to no lights, not a failure" <|
                \_ ->
                    decode (withLights "")
                        |> Result.map (.lighting >> .lights)
                        |> Expect.equal (Ok [])
            , test "a malformed light fails the whole decode rather than being silently dropped" <|
                \_ ->
                    decode (withLights """, "lights": [ { "id": 0 } ]""")
                        |> Expect.err
            ]
        , describe "codec: decodes a real, trimmed slice of Game/Bank.json (BankFixture -- see its own doc), lights and all" <|
            [ test "decodes successfully" <|
                \_ ->
                    decode BankFixture.json
                        |> Expect.ok
            , test "its one real light: converted position, rgb color, radii, no flicker or clipping" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (.lighting >> .lights)
                        |> Expect.equal
                            (Ok
                                [ { id = 0
                                  , position = Vec2 64 67
                                  , color = Color.Extra.fromString "#fffc91"
                                  , innerRadius = 41
                                  , outerRadius = 60
                                  , flicker = Nothing
                                  , clipping = Nothing
                                  , on = True
                                  }
                                ]
                            )
            , test "name/background/sheet/pixelScale" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (\s -> { name = s.name, background = s.background, sheet = s.sheet, pixelScale = s.pixelScale })
                        |> Expect.equal (Ok { name = "Bank", background = [ "background" ], sheet = "Bank", pixelScale = 4 })
            , test "ambientLight decodes the real file's #rrggbbaa hex into a real Color" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (.lighting >> .ambient)
                        |> Expect.equal (Ok (Color.Extra.fromString "#a18993ff"))
            , test "all four layers, in file order" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .layers
                        |> Expect.equal
                            (Ok
                                [ LayerEntry [ "near_foreground" ] (Vec2 1.35 1) -2
                                , LayerEntry [ "foreground" ] (Vec2 1.2 1) -1
                                , LayerEntry [ "sky" ] (Vec2 0.25 1) 2
                                , LayerEntry [ "hills" ] (Vec2 0.75 1) 1
                                ]
                            )
            , test "the trimmed fixture's 5 real objects, by kind -- one of each ObjectKind, plus a second Default" <|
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
                        |> Expect.equal (Ok { total = 5, default = 2, prop = 1, trigger = 1, spot = 1 })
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
                                    (Just (Rect -14 -12 27 25))
                                    (Just Back)
                                    (Just 142)
                                    [ Animation "closed" Nothing Nothing False (Frames [ "bank_clock3", "bank_clock2", "bank_clock1" ]) Nothing []
                                    , Animation "open" Nothing Nothing False (Frames [ "bank_clock1", "bank_clock2", "bank_clock3" ]) Nothing []
                                    ]
                                    Nothing
                                    (Just (Vec2 9 -90))
                                    (Just Back)
                                ]
                            )
            , test "3 of the trimmed fixture's 5 objects have real animations, 5 animation entries total" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (\s ->
                                { objectsWithAnimations = s.objects |> List.filter (\o -> not (List.isEmpty o.animations)) |> List.length
                                , totalAnimationEntries = s.objects |> List.concatMap .animations |> List.length
                                }
                            )
                        |> Expect.equal (Ok { objectsWithAnimations = 3, totalAnimationEntries = 5 })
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
            , test "size" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .size
                        |> Expect.equal (Ok (Vec2 624 180))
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
        , describe "Scene.void -- the scene before the boot scripts enter a real one"
            [ test "is empty: no layers, objects, walkboxes, lights or Zak table" <|
                \_ ->
                    ( ( Scene.void.layers, Scene.void.objects, Scene.void.walkboxes )
                    , ( Scene.void.lighting.lights, Scene.void.zakBehavior )
                    )
                        |> Expect.equal ( ( [], [], [] ), ( [], Nothing ) )
            , test "has an id below every numbered scene's" <|
                \_ ->
                    Scene.void.id |> Expect.lessThan Engine.firstSceneId
            , test "leaving it runs no exit" <|
                \_ ->
                    Scene.runExit Scene.void (Zak.init () [])
                        |> Tuple.first
                        |> Expect.equal []
            , test "isVoid tells it from a numbered scene" <|
                \_ ->
                    let
                        diner =
                            Scene.make "Diner"
                    in
                    [ Scene.isVoid Scene.void, Scene.isVoid { diner | id = Engine.firstSceneId } ]
                        |> Expect.equal [ True, False ]
            ]
        , describe "make / parseScaling" <|
            [ test "make defaults zakBehavior to Nothing -- real behavior is attached later, by id" <|
                \_ ->
                    (Scene.make "Diner").zakBehavior
                        |> Expect.equal Nothing
            , test "decoding a real scene defaults zakBehavior the same way make does -- it isn't in the JSON at all" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map .zakBehavior
                        |> Expect.equal (Ok Nothing)
            , test "parseScaling keeps every point, sorted by y whatever the source order -- the JSON is already top-down (scripts/convert_wimpy.py)" <|
                \_ ->
                    Scene.parseScaling [ "1.2@180", "1.0@122", ".85@102" ]
                        |> Expect.equal [ { y = 102, scale = 0.85 }, { y = 122, scale = 1.0 }, { y = 180, scale = 1.2 } ]
            , test "parseScaling skips unparsable entries; no data at all is an empty curve" <|
                \_ ->
                    Expect.all
                        [ \_ -> Scene.parseScaling [ "oops", ".80@98" ] |> Expect.equal [ { y = 98, scale = 0.8 } ]
                        , \_ -> Scene.parseScaling [] |> Expect.equal []
                        ]
                        ()
            , test "scaleAt: an empty curve is a flat 1.0" <|
                \_ ->
                    Scene.scaleAt [] 42
                        |> Expect.within (Expect.Absolute 0.0001) 1
            , test "scaleAt: a single point is that point's scale everywhere" <|
                \_ ->
                    Scene.scaleAt [ { y = 50, scale = 0.7 } ] 200
                        |> Expect.within (Expect.Absolute 0.0001) 0.7
            , test "scaleAt on Diner's two-point curve: exact at both points, linear between, clamped outside" <|
                \_ ->
                    let
                        curve =
                            Scene.parseScaling [ "1.304@166", ".80@98" ]
                    in
                    Expect.all
                        [ \_ -> Scene.scaleAt curve 166 |> Expect.within (Expect.Absolute 0.0001) 1.304
                        , \_ -> Scene.scaleAt curve 98 |> Expect.within (Expect.Absolute 0.0001) 0.8
                        , \_ -> Scene.scaleAt curve 132 |> Expect.within (Expect.Absolute 0.0001) ((1.304 + 0.8) / 2)
                        , \_ -> Scene.scaleAt curve 0 |> Expect.within (Expect.Absolute 0.0001) 0.8
                        , \_ -> Scene.scaleAt curve 240 |> Expect.within (Expect.Absolute 0.0001) 1.304
                        ]
                        ()
            , test "scaleAt on Bank's three-point curve interpolates within each segment, not straight from the first point to the last" <|
                \_ ->
                    let
                        curve =
                            Scene.parseScaling [ "1.2@180", "1.0@122", ".85@102" ]
                    in
                    Expect.all
                        [ \_ -> Scene.scaleAt curve 122 |> Expect.within (Expect.Absolute 0.0001) 1.0
                        , \_ -> Scene.scaleAt curve 112 |> Expect.within (Expect.Absolute 0.0001) 0.925
                        , \_ -> Scene.scaleAt curve 151 |> Expect.within (Expect.Absolute 0.0001) 1.1
                        ]
                        ()
            , test "scaleAt on MainStreet's base curve: the sidewalk (feet at y 154, below the last point) is full size" <|
                \_ ->
                    let
                        curve =
                            Scene.parseScaling [ "1.0@151", "0.8@140", "0.60@130" ]
                    in
                    Expect.all
                        [ \_ -> Scene.scaleAt curve 154 |> Expect.within (Expect.Absolute 0.0001) 1.0
                        , \_ -> Scene.scaleAt curve 140 |> Expect.within (Expect.Absolute 0.0001) 0.8
                        , \_ -> Scene.scaleAt curve 135 |> Expect.within (Expect.Absolute 0.0001) 0.7
                        ]
                        ()
            ]
        , describe "runEnter / runExit (the scene's Zak enter/exit hooks)" <|
            [ test "enter runs as a thread the scene owns: it can wait, and what it starts is the scene's" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door):
                                        Thread.start(function(): Thread.wait_for(10) end)
                                        Thread.wait_for(1)
                                        Actor.say_line(self, "Later.")
                                        return nil
                                    end
                                })
                                """

                        scene =
                            Scene.make "Diner" |> Scene.setZakBehavior value |> (\diner -> { diner | id = 3 })

                        ( changes, entered ) =
                            Scene.runEnter scene state

                        said world =
                            hostEffects world |> List.filter (\effect -> effect.name == "say_line") |> List.length
                    in
                    ( ( List.member (ActorSay 3 "Later." []) changes, Zak.threadCount entered )
                    , ( Zak.hasThreads (Engine.sceneThreadsOwner 3) entered, said (Tuple.second (Zak.tick 1 entered)) )
                    )
                        |> Expect.equal ( ( False, 2 ), ( True, 1 ) )
            , test "entering starts the scene's music and ambience, global; entering another with the same music leaves it, and one with no ambience stops it" <|
                \_ ->
                    let
                        -- `define_scene` makes each scene a global.
                        ( _, state ) =
                            runWithState
                                """
                                define_scene("Diner", { music_pool = "town", ambient_sound = "event:/ambients/inside" })
                                define_scene("AStreet", { music_pool = "town" })
                                return nil
                                """

                        scenes =
                            [ "Diner", "AStreet" ]
                                |> List.filterMap (\name -> Zak.getGlobal name state |> Maybe.map (\value -> Scene.make name |> Scene.setZakBehavior value))

                        enterAll =
                            List.foldl
                                (\scene ( changes, world ) ->
                                    Scene.runEnter scene world |> Tuple.mapFirst ((++) changes)
                                )
                                ( [], state )
                                scenes

                        sounds =
                            Tuple.first enterAll
                                |> List.filterMap
                                    (\change ->
                                        case change of
                                            SoundPlay { handle, event, global } ->
                                                Just ( "play", handle, ( event, global ) )

                                            SoundStop handle ->
                                                Just ( "stop", handle, ( "", True ) )

                                            _ ->
                                                Nothing
                                    )
                    in
                    sounds
                        |> Expect.equal
                            [ ( "play", 1, ( "event:/music/town", True ) )
                            , ( "play", 2, ( "event:/ambients/inside", True ) )
                            , ( "stop", 2, ( "", True ) )
                            ]
            , test "runExit stops the scene's threads, those its exit starts included" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door):
                                        Thread.start(function(): Thread.wait_for(10) end)
                                        return nil
                                    end,
                                    exit = function(self):
                                        Thread.start(function(): Thread.wait_for(10) end)
                                        return nil
                                    end
                                })
                                """

                        scene =
                            Scene.make "Diner" |> Scene.setZakBehavior value |> (\diner -> { diner | id = 3 })

                        ( _, entered ) =
                            Scene.runEnter scene state

                        ( _, left ) =
                            Scene.runExit scene entered
                    in
                    ( Zak.threadCount entered, Zak.threadCount left )
                        |> Expect.equal ( 1, 0 )
            , test "no zakBehavior at all -- entering and exiting change nothing" <|
                \_ ->
                    let
                        ( _, state ) =
                            runWithState "return 1"

                        scene =
                            Scene.make "Diner"
                    in
                    ( Tuple.first (Scene.runEnter scene state), Tuple.first (Scene.runExit scene state) )
                        |> Expect.equal ( [], [] )
            , test "a zakBehavior with an enter field runs it" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door):
                                        Actor.say_line(self, "Something smells delicious.")
                                        return nil
                                    end
                                })
                                """

                        scene =
                            Scene.make "Diner"
                                |> Scene.setZakBehavior value

                        ( changes, _ ) =
                            Scene.runEnter scene state
                    in
                    -- The first three are define_scene's own, for the seeded Diner
                    -- objects the script left out.
                    changes
                        |> Expect.equal
                            [ ActorSetInteractive 3002 False
                            , ActorSetInteractive 3000 False
                            , ActorSetInteractive 3001 False
                            , ActorSay 3 "Something smells delicious." []
                            ]
            , test "a zakBehavior that doesn't define exit changes nothing, not an error" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door): return nil end
                                })
                                """

                        scene =
                            Scene.make "Diner"
                                |> Scene.setZakBehavior value

                        ( changes, _ ) =
                            Scene.runExit scene state
                    in
                    changes |> Expect.equal []
            , test "an enter body raising an error becomes a ScriptError, and state is left as it was before the call" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door): return this_name_is_undefined end
                                })
                                """

                        scene =
                            Scene.make "Diner"
                                |> Scene.setZakBehavior value

                        ( changes, newState ) =
                            Scene.runEnter scene state
                    in
                    Expect.all
                        [ \_ ->
                            case changes of
                                [ ScriptError message ] ->
                                    String.contains "is not defined" message |> Expect.equal True

                                other ->
                                    Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
                        , \_ -> newState |> Expect.equal state
                        ]
                        ()
            ]
        , test "Scene.current() returns whatever Scene.stampCurrent last stamped into _current_scene" <|
            \_ ->
                let
                    state1 =
                        (Zak.init DefineHelpersFixture.emptyGame (ScriptSystem.natives ++ ScriptActor.natives ++ Scene.natives ++ Sound.natives) |> DefineHelpersFixture.seedScenes)

                    ( sceneTable, state2 ) =
                        Zak.newTable [] state1

                    scene =
                        Scene.make "Diner" |> Scene.setZakBehavior sceneTable

                    stampedState =
                        Scene.stampCurrent scene state2
                in
                Zak.run "return Scene.current()" stampedState
                    |> Result.map Tuple.first
                    |> Expect.equal (Ok sceneTable)
        , describe "Scene.enter_from(door) -- queues an enter_scene effect naming the live Actor.select-ed actor and the door's own id, bridged into Engine.WorldChange.SceneEnterFrom by Main.elm's own handler (out of reach at this native-dispatch layer -- see that handler's own tests/doc)" <|
            [ test "queues an enter_scene effect naming the live selected actor and the door's own id" <|
                \_ ->
                    case
                        runWithStateResult
                            """
                            let door = define_actor("MainStreetDoor", {})
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            Scene.enter_from(door)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible" && e.name /= "select_actor") (hostEffects state)
                                |> Expect.equal [ { name = "enter_scene", args = [ Number 1001, Number 1000 ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "it stops the current scene's threads right away, and keeps the actor's action, which carries on" <|
                \_ ->
                    let
                        runAs owner source world =
                            Zak.run source (Zak.setThreadOwner owner world)
                                |> Result.map Tuple.second
                                |> Result.mapError Zak.errorProblem

                        stampDiner world =
                            case Zak.getGlobal "Diner" world of
                                Just diner ->
                                    Scene.stampCurrent (Scene.make "Diner" |> Scene.setZakBehavior diner) world

                                Nothing ->
                                    world
                    in
                    case
                        runWithStateResult
                            """
                            let setup = function():
                                define_scene("Diner", {})
                                return nil
                            end
                            setup()
                            let door = define_actor("MainStreetDoor", {})
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            let ran = { scene = false, action = false }
                            return ran
                            """
                            |> Result.andThen
                                (\( ran, world ) ->
                                    stampDiner world
                                        |> runAs (Engine.sceneThreadsOwner 3) "Thread.start(function():\n    Thread.wait_for(10)\n    ran.scene = true\nend)"
                                        |> Result.andThen (runAs (Engine.actionThreadsOwner 1000) "Thread.start(function():\n    Thread.wait_for(10)\n    ran.action = true\nend)")
                                        |> Result.andThen (runAs (Engine.actionThreadsOwner 1000) "Scene.enter_from(door)")
                                        |> Result.map (Tuple.pair ran)
                                )
                    of
                        Ok ( ran, world ) ->
                            let
                                ( _, finished ) =
                                    Zak.tick 10 world
                            in
                            ( Zak.threadCount world, Zak.fields ran finished )
                                |> Expect.equal ( 1, Just (Dict.fromList [ ( "scene", Bool False ), ( "action", Bool True ) ]) )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "fails loudly if no actor has been selected yet -- a real error, not a silent no-op" <|
                \_ ->
                    runWithStateResult
                        """
                        let door = define_actor("MainStreetDoor", {})
                        return Scene.enter_from(door)
                        """
                        |> Expect.equal (Err (UndefinedName "_current_actor"))
            , test "a door argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithStateResult
                            """
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            return Scene.enter_from({ name = "nope" })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "a door table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.enter_from()"
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 0 }))
            ]
        , describe "Scene.start_thread(fn) -- a thread owned by the current scene, whoever starts it" <|
            let
                -- `Diner` as the current scene (id 3), Delores selected,
                -- and `ran` recording which threads finished.
                setup =
                    runWithStateResult
                        """
                        let setup = function():
                            define_scene("Diner", {})
                            return nil
                        end
                        setup()
                        let door = define_actor("MainStreetDoor", {})
                        let hero = define_actor("Delores", {})
                        Actor.select(hero)
                        let ran = { value = false }
                        return ran
                        """
                        |> Result.map
                            (\( ran, world ) ->
                                case Zak.getGlobal "Diner" world of
                                    Just diner ->
                                        ( ran, Scene.stampCurrent (Scene.make "Diner" |> Scene.setZakBehavior diner) world )

                                    Nothing ->
                                        ( ran, world )
                            )

                -- `source` run from a verb: as the actor's action.
                runAsAction source world =
                    Zak.run source (Zak.setThreadOwner (Engine.actionThreadsOwner 1000) world)
                        |> Result.map Tuple.second
                        |> Result.mapError Zak.errorProblem

                startFromVerb =
                    "Scene.start_thread(function():\n    Thread.wait_for(10)\n    ran.value = true\nend)"

                ranAfter : Float -> ( Value, World Game ) -> Maybe Value
                ranAfter seconds ( ran, world ) =
                    Zak.tick seconds world |> Tuple.second |> Zak.getField "value" ran
            in
            [ test "the thread runs" <|
                \_ ->
                    setup
                        |> Result.andThen (\( ran, world ) -> runAsAction startFromVerb world |> Result.map (Tuple.pair ran))
                        |> Result.map (ranAfter 10)
                        |> Expect.equal (Ok (Just (Bool True)))
            , test "gives back the thread's id, which Thread.stop takes" <|
                \_ ->
                    setup
                        |> Result.andThen (\( ran, world ) -> runAsAction ("let id = " ++ startFromVerb ++ "\nThread.stop(id)") world |> Result.map (Tuple.pair ran))
                        |> Result.map (ranAfter 10)
                        |> Expect.equal (Ok (Just (Bool False)))
            , test "started from a verb, the actor's next click doesn't stop it: the scene owns it" <|
                \_ ->
                    setup
                        |> Result.andThen (\( ran, world ) -> runAsAction startFromVerb world |> Result.map (Tuple.pair ran))
                        |> Result.map (\( ran, world ) -> ( ran, Zak.stopThreads (Engine.actionThreadsOwner 1000) world ))
                        |> Result.map (ranAfter 10)
                        |> Expect.equal (Ok (Just (Bool True)))
            , test "leaving the scene stops it" <|
                \_ ->
                    setup
                        |> Result.andThen (\( ran, world ) -> runAsAction startFromVerb world |> Result.map (Tuple.pair ran))
                        |> Result.andThen (\( ran, world ) -> runAsAction "Scene.enter_from(door)" world |> Result.map (Tuple.pair ran))
                        |> Result.map (ranAfter 10)
                        |> Expect.equal (Ok (Just (Bool False)))
            , test "right after Scene.enter_from it's still the old scene's, so leaving that scene stops it" <|
                \_ ->
                    setup
                        |> Result.andThen (\( ran, world ) -> runAsAction ("Scene.enter_from(door)\n" ++ startFromVerb) world |> Result.map (Tuple.pair ran))
                        |> Result.map (\( ran, world ) -> ( ran, Scene.runExit (Scene.make "Diner" |> (\diner -> { diner | id = 3 })) world |> Tuple.second ))
                        |> Result.map (ranAfter 10)
                        |> Expect.equal (Ok (Just (Bool False)))
            , test "fails with no current scene" <|
                \_ ->
                    runWithStateResult "return Scene.start_thread(function(): return nil end)"
                        |> Expect.equal (Err (UndefinedName "_current_scene"))
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.start_thread()"
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 0 }))
            ]
        , describe "Scene.transition(name, time) -- queues a start_fx effect naming a whole-screen scene effect and its duration, bridged into Engine.WorldChange.StartFx by Main.elm's own handler; fire-and-continue, a script waits out the duration itself via Thread.wait_for" <|
            [ test "queues a start_fx effect for each real effect name" <|
                \_ ->
                    case
                        runWithStateResult
                            """
                            Scene.transition("blinds_down", 0.4)
                            Scene.transition("blinds_up", 0.4)
                            Scene.transition("fade_out", 1.0)
                            Scene.transition("fade_in", 1.0)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            (hostEffects state)
                                |> Expect.equal
                                    [ { name = "start_fx", args = [ String "blinds_down", Number 0.4 ] }
                                    , { name = "start_fx", args = [ String "blinds_up", Number 0.4 ] }
                                    , { name = "start_fx", args = [ String "fade_out", Number 1.0 ] }
                                    , { name = "start_fx", args = [ String "fade_in", Number 1.0 ] }
                                    ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an unknown effect name is a Problem, not a crash" <|
                \_ ->
                    case runWithStateResult "return Scene.transition(\"sparkle\", 0.4)" of
                        Err (Problem message) ->
                            String.contains "sparkle" message |> Expect.equal True

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a non-number time argument is a TypeError, not a crash" <|
                \_ ->
                    case runWithStateResult "return Scene.transition(\"blinds_down\", \"fast\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a number (duration in seconds)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.transition(\"blinds_down\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Scene.flash(color, time) -- queues a flash effect, bridged into Engine.WorldChange.StartFx" <|
            [ test "queues a flash effect with the color and the time" <|
                \_ ->
                    case runWithStateResult "Scene.flash(\"#80ffffff\", 0.5)\nreturn nil" of
                        Ok ( _, state ) ->
                            hostEffects state
                                |> Expect.equal [ { name = "flash", args = [ String "#80ffffff", Number 0.5 ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a color that isn't #rrggbb or #rrggbbaa is a Problem" <|
                \_ ->
                    case runWithStateResult "return Scene.flash(\"white\", 0.25)" of
                        Err (Problem message) ->
                            String.contains "white" message |> Expect.equal True

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a time of 0 is a Problem" <|
                \_ ->
                    case runWithStateResult "return Scene.flash(\"#ffffff\", 0)" of
                        Err (Problem _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a non-string color is a TypeError" <|
                \_ ->
                    case runWithStateResult "return Scene.flash(1, 0.25)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a color string" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a non-number time is a TypeError" <|
                \_ ->
                    case runWithStateResult "return Scene.flash(\"#ffffff\", \"fast\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a number (duration in seconds)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.flash(\"#ffffff\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Scene.set_ambient_light(scene, color) -- queues a set_ambient_light effect, bridged into Engine.WorldChange.SceneSetAmbientLight" <|
            [ test "queues the effect with the scene's id and the color" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nScene.set_ambient_light(diner, \"#97b3a5\")\nreturn nil" of
                        Ok ( _, state ) ->
                            hostEffects state
                                |> List.filter (\effect -> effect.name == "set_ambient_light")
                                |> Expect.equal [ { name = "set_ambient_light", args = [ Number 3, String "#97b3a5" ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an object of the scene isn't a scene: a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_ambient_light(diner.radio, \"#97b3a5\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a scene table" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a table with no id is a TypeError" <|
                \_ ->
                    case runWithStateResult "return Scene.set_ambient_light({}, \"#97b3a5\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a scene table" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a color that isn't #rrggbb or #rrggbbaa is a Problem" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_ambient_light(diner, \"green\")" of
                        Err (Problem message) ->
                            String.contains "green" message |> Expect.equal True

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a non-string color is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_ambient_light(diner, 1)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a color string" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.set_ambient_light(\"#97b3a5\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Scene.enable_light(scene, id, on) -- queues an enable_light effect, bridged into Engine.WorldChange.SceneEnableLight" <|
            [ test "queues the effect with the scene's id, the light's id and the state" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nScene.enable_light(diner, 2, false)\nreturn nil" of
                        Ok ( _, state ) ->
                            hostEffects state
                                |> List.filter (\effect -> effect.name == "enable_light")
                                |> Expect.equal [ { name = "enable_light", args = [ Number 3, Number 2, Bool False ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an object of the scene isn't a scene: a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.enable_light(diner.radio, 2, true)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a scene table" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a fractional or negative id is a Problem" <|
                \_ ->
                    [ "1.5", "-1" ]
                        |> List.map
                            (\id ->
                                case runWithStateResult ("let diner = define_scene(\"Diner\", {})\nreturn Scene.enable_light(diner, " ++ id ++ ", true)") of
                                    Err (Problem _) ->
                                        True

                                    _ ->
                                        False
                            )
                        |> Expect.equal [ True, True ]
            , test "a non-number id is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.enable_light(diner, \"2\", true)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a light id (a number)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a non-boolean state is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.enable_light(diner, 2, 1)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a boolean" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.enable_light(2, true)"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 2 }))
            ]
        , describe "Scene.set_layer_visible(scene, layer, visible) -- queues a set_scene_layer_visible effect, bridged into Engine.WorldChange.SceneSetLayerVisible" <|
            [ test "queues the effect with the scene's id, the layer number and the state" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nScene.set_layer_visible(diner, -1, false)\nreturn nil" of
                        Ok ( _, state ) ->
                            hostEffects state
                                |> List.filter (\effect -> effect.name == "set_scene_layer_visible")
                                |> Expect.equal [ { name = "set_scene_layer_visible", args = [ Number 3, Number -1, Bool False ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an object of the scene isn't a scene: a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_layer_visible(diner.radio, -1, true)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a scene table" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a fractional layer number is a Problem" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_layer_visible(diner, -1.5, true)" of
                        Err (Problem _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a layer named instead of numbered is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_layer_visible(diner, \"foreground_light\", true)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a layer number" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a non-boolean state is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_layer_visible(diner, -1, 1)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a boolean" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.set_layer_visible(-1, true)"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 2 }))
            ]
        , describe "setLayerVisible / layerWarning / shownLayerMeshes"
            (let
                bathroom =
                    Scene.make "Bathroom"

                lit =
                    { bathroom
                        | id = 4
                        , layers =
                            [ LayerEntry [ "foreground_light" ] (Vec2 1 1) -1
                            , LayerEntry [ "foreground_dim" ] (Vec2 1 1) -2
                            , LayerEntry [ "foreground_dark" ] (Vec2 1 1) -3
                            ]
                    }

                diner =
                    Scene.make "Diner"

                scenes =
                    Zipper.fromCons lit [ { diner | id = 3 } ]

                hiddenIn name zipper =
                    Zipper.toList zipper
                        |> List.filter (\scene -> scene.name == name)
                        |> List.concatMap (.hiddenLayers >> Set.toList)

                mesh zOrder =
                    { zOrder = zOrder, sortKey = 0, parallax = Vec2 1 1, mesh = WebGL.triangles [] }
             in
             [ test "hiding layers of one scene leaves the others alone, and showing one again unhides it" <|
                \_ ->
                    scenes
                        |> Scene.setLayerVisible 4 -1 False
                        |> Scene.setLayerVisible 4 -2 False
                        |> Scene.setLayerVisible 4 -1 True
                        |> (\result -> ( hiddenIn "Bathroom" result, hiddenIn "Diner" result, Zipper.current result |> .name ))
                        |> Expect.equal ( [ -2 ], [], "Bathroom" )
             , test "every layer starts shown" <|
                \_ -> lit.hiddenLayers |> Set.isEmpty |> Expect.equal True
             , test "a layer the scene has, and the background (0): no warning" <|
                \_ -> [ Scene.layerWarning -2 lit, Scene.layerWarning 0 lit ] |> Expect.equal [ Nothing, Nothing ]
             , test "a layer number the scene doesn't have: a warning listing the ones it has" <|
                \_ ->
                    Scene.layerWarning -4 lit
                        |> Expect.equal (Just "Bathroom has no layer -4 (its layers: -3, -2, -1, 0)")
             , test "shownLayerMeshes drops the hidden layers' meshes" <|
                \_ ->
                    Scene.shownLayerMeshes { lit | hiddenLayers = Set.fromList [ -1, -3 ] } [ mesh -3, mesh -2, mesh -1, mesh 0 ]
                        |> List.map .zOrder
                        |> Expect.equal [ -2, 0 ]
             ]
            )
        , describe "Scene.set_walkbox_visible(scene, name, visible) -- queues a set_scene_walkbox_visible effect, bridged into Engine.WorldChange.SceneSetWalkboxVisible" <|
            [ test "queues the effect with the scene's id, the walkbox name and the state" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nScene.set_walkbox_visible(diner, \"jail_door\", false)\nreturn nil" of
                        Ok ( _, state ) ->
                            hostEffects state
                                |> List.filter (\effect -> effect.name == "set_scene_walkbox_visible")
                                |> Expect.equal [ { name = "set_scene_walkbox_visible", args = [ Number 3, String "jail_door", Bool False ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an object of the scene isn't a scene: a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_walkbox_visible(diner.radio, \"jail_door\", true)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a scene table" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a walkbox numbered instead of named is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_walkbox_visible(diner, 2, true)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a walkbox name" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a non-boolean state is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_walkbox_visible(diner, \"jail_door\", 1)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a boolean" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.set_walkbox_visible(\"jail_door\", true)"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 2 }))
            ]
        , describe "setWalkboxVisible / walkboxWarning"
            (let
                box name x0 x1 =
                    Walkbox name [ Vec2 x0 0, Vec2 x1 0, Vec2 x1 50, Vec2 x0 50 ]

                -- The SheriffsOffice's shape: the jail touches the office
                -- floor only through the small doorway walkbox.
                sheriffsOffice =
                    Scene.make "SheriffsOffice"

                office =
                    let
                        walkboxes =
                            [ box Nothing 0 100, box (Just "jail_door") 100 110, box (Just "jail") 110 200 ]
                    in
                    { sheriffsOffice | id = 5, walkboxes = walkboxes, walkRegions = Pathfinding.regions walkboxes }

                diner =
                    Scene.make "Diner"

                scenes =
                    Zipper.fromCons office [ { diner | id = 3 } ]

                inOffice zipper =
                    Zipper.toList zipper
                        |> List.filter (\scene -> scene.name == "SheriffsOffice")
                        |> List.map (\scene -> ( Set.toList scene.hiddenWalkboxes, List.length scene.walkRegions ))
             in
             [ test "every walkbox starts shown, and the doorway joins the office and the jail in one region" <|
                \_ -> inOffice scenes |> Expect.equal [ ( [], 1 ) ]
             , test "hiding the doorway cuts the jail off: two regions" <|
                \_ ->
                    scenes
                        |> Scene.setWalkboxVisible 5 "jail_door" False
                        |> inOffice
                        |> Expect.equal [ ( [ "jail_door" ], 2 ) ]
             , test "showing it again joins them back, and leaves the current scene alone" <|
                \_ ->
                    scenes
                        |> Scene.setWalkboxVisible 5 "jail_door" False
                        |> Scene.setWalkboxVisible 5 "jail_door" True
                        |> (\result -> ( inOffice result, Zipper.current result |> .name ))
                        |> Expect.equal ( [ ( [], 1 ) ], "SheriffsOffice" )
             , test "hiding one that's already hidden changes nothing" <|
                \_ ->
                    let
                        hidden =
                            Scene.setWalkboxVisible 5 "jail_door" False scenes
                    in
                    Scene.setWalkboxVisible 5 "jail_door" False hidden
                        |> Expect.equal hidden
             , test "another scene's walkboxes are left alone" <|
                \_ ->
                    scenes
                        |> Scene.setWalkboxVisible 3 "jail_door" False
                        |> inOffice
                        |> Expect.equal [ ( [], 1 ) ]
             , test "a named walkbox the scene has: no warning" <|
                \_ -> Scene.walkboxWarning "jail" office |> Expect.equal Nothing
             , test "a name it doesn't have: a warning listing the named ones" <|
                \_ ->
                    Scene.walkboxWarning "jail_dor" office
                        |> Expect.equal (Just "SheriffsOffice has no walkbox named \"jail_dor\" (its named walkboxes: jail_door, jail)")
             , test "a scene with no named walkboxes says so" <|
                \_ ->
                    Scene.walkboxWarning "jail_door" diner
                        |> Expect.equal (Just "Diner has no walkbox named \"jail_door\" (none of its walkboxes has a name)")
             ]
            )
        , describe "enableLight" <|
            [ test "switches only that scene's light, and keeps the current scene" <|
                \_ ->
                    let
                        lamp id =
                            { id = id
                            , position = Vec2 0 0
                            , color = Color.white
                            , innerRadius = 10
                            , outerRadius = 20
                            , flicker = Nothing
                            , clipping = Nothing
                            , on = True
                            }

                        lit scene =
                            { scene | lighting = { ambient = Color.white, lights = [ lamp 0, lamp 1 ] } }

                        diner =
                            Scene.make "Diner"

                        aStreet =
                            Scene.make "AStreet"

                        scenes =
                            Zipper.fromCons (lit { diner | id = 3 }) [ lit { aStreet | id = 1 } ]
                                |> Scene.enableLight 3 1 False
                    in
                    ( Zipper.current scenes |> .name
                    , Zipper.toList scenes |> List.map (\scene -> ( scene.name, List.map .on scene.lighting.lights ))
                    )
                        |> Expect.equal ( "Diner", [ ( "Diner", [ True, False ] ), ( "AStreet", [ True, True ] ) ] )
            ]
        , describe "setAmbientLight" <|
            [ test "changes only that scene's ambient light, and keeps the current scene" <|
                \_ ->
                    let
                        diner =
                            Scene.make "Diner"

                        aStreet =
                            Scene.make "AStreet"

                        dark =
                            Color.rgb255 0x97 0xB3 0xA5

                        scenes =
                            Zipper.fromCons { diner | id = 3 } [ { aStreet | id = 1 } ]
                                |> Scene.setAmbientLight 3 dark
                    in
                    ( Zipper.current scenes |> .name
                    , Zipper.toList scenes |> List.map (\scene -> ( scene.name, scene.lighting.ambient ))
                    )
                        |> Expect.equal ( "Diner", [ ( "Diner", dark ), ( "AStreet", Color.white ) ] )
            ]
        ]
