module Test.Engine.Scene exposing (suite)

import AltMath.Vector2 exposing (Vec2, vec2)
import Codec
import Color
import Color.Extra
import Dict
import Engine.Actor as EngineActor
import Engine.Animation exposing (Animation, Content(..))
import Engine.Camera as Camera
import Engine.Direction exposing (Direction(..))
import Engine.Game as Game exposing (Game)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Cutscene as CutsceneNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Natives.Sound as SoundNatives
import Engine.Natives.Thread as ThreadNatives
import Engine.Pathfinding as Pathfinding
import Engine.Rect as Rect exposing (Rect)
import Engine.Scene as Scene exposing (LayerEntry, ObjectEntry, ObjectKind(..), Scene)
import Engine.SceneFx as SceneFx
import Engine.SceneText as SceneText
import Engine.Sound as Sound
import Engine.Walkbox exposing (Walkbox)
import Expect
import Json.Decode
import Json.Encode
import List.Zipper as Zipper
import Set
import Test exposing (Test, describe, test)
import Test.Engine.BankFixture as BankFixture
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.HostEffects exposing (hostEffects)
import Time
import WebGL
import Zak exposing (Effect(..), Error, LogLevel(..), Problem(..), Value(..), World)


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
            "names": [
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
            }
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


{-| A game in these scenes, after the void one it starts in.
-}
gameIn : List Scene -> Game
gameIn scenes =
    Game.init (Zipper.fromCons Scene.void scenes) (Camera.init { pixelScale = 4, size = vec2 320 180 }) Dict.empty


{-| A fresh world seeded with `Engine.Natives.Game.natives` (`_create_actor`/
`_register_global`, needed by `define_scene`'s own Zak body),
`Engine.Natives.Actor.natives` (`say_line`, so an `enter`/`exit` body can
actually change something), and `Engine.Natives.Scene.natives`
(`Scene.enter_from`/`Scene.current`/`Scene.fade_out`…, the natives
actually under test below) -- used by the `runEnter`/`runExit` tests below. `define_scene`/`define_object` themselves
are real Zak source now (`shared/SystemHelpers.zak`), imported here via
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
by the `Scene.enter_from`/`Scene.fade_out`… tests below, which assert
on real `Problem` cases (`UndefinedName`/`TypeError`/`Problem`/
`WrongArgCount`), not just the happy path `runWithState` itself covers.
-}
runWithStateResult : String -> Result Problem ( Value, World Game )
runWithStateResult =
    runPrepared identity


{-| `runWithStateResult`, in a world `prepare` changed first: the player in
another scene (`DefineHelpersFixture.inScene`, `beforeAnyScene`), or a
scene with a light (`withLamp`).
-}
runPrepared : (World Game -> World Game) -> String -> Result Problem ( Value, World Game )
runPrepared prepare source =
    let
        state0 =
            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ SoundNatives.natives ++ ThreadNatives.natives ++ CutsceneNatives.natives)

        state1 =
            DefineHelpersFixture.loadHelpers state0 |> prepare
    in
    Zak.run source state1 |> Result.mapError Zak.errorProblem


{-| The game before the first scene is entered: the player in `Scene.void`.
-}
beforeAnyScene : World Game -> World Game
beforeAnyScene =
    Zak.updateGame (\g -> { g | scenes = Zipper.singleton Scene.void })


{-| The Diner (3) with one light, `2`, on.
-}
withLamp : World Game -> World Game
withLamp =
    let
        lamp =
            { id = 2
            , position = Vec2 0 0
            , color = Color.white
            , innerRadius = 10
            , outerRadius = 20
            , flicker = Nothing
            , clipping = Nothing
            , on = True
            }

        lit scene =
            if scene.id == 3 then
                { scene | lighting = { ambient = Color.white, lights = [ lamp ] } }

            else
                scene
    in
    Zak.updateGame (\g -> { g | scenes = Zipper.map lit g.scenes })


{-| The town music and the inside ambience, 100 s each.
-}
musicAndAmbience : Sound.Lengths
musicAndAmbience =
    Dict.fromList [ ( "music/town.mp3", 100 ), ( "ambients/inside.mp3", 100 ) ]


{-| The scene with this id, as the game holds it.
-}
sceneIn : Int -> World Game -> Maybe Scene
sceneIn id world =
    Scene.find id (Zak.game world).scenes |> Maybe.map Zipper.current


{-| What `f` logs in `world`, and the world after it,
with its queue taken.
-}
queuedBy : (World Game -> World Game) -> World Game -> ( List Effect, World Game )
queuedBy f world =
    let
        ( effects, after ) =
            Zak.takeEffects (f (Zak.takeEffects world |> Tuple.second))
    in
    ( effects, after )


{-| The lines logged in `world` at `level`, in order.
-}
logged : LogLevel -> World Game -> List String
logged level world =
    Zak.takeEffects world
        |> Tuple.first
        |> List.filterMap
            (\effect ->
                case effect of
                    Log at message ->
                        if at == level then
                            Just message

                        else
                            Nothing

                    _ ->
                        Nothing
            )


{-| The warnings logged in `world`, in order.
-}
warnings : World Game -> List String
warnings world =
    Zak.takeEffects world
        |> Tuple.first
        |> List.filterMap
            (\effect ->
                case effect of
                    Log LogWarning message ->
                        Just message

                    _ ->
                        Nothing
            )


suite : Test
suite =
    describe "Engine.Scene"
        [ describe "engine ids (numbers; characters from 1000, scene objects from 3000, scenes in their own namespace)" <|
            [ test "the kind, not the id, says what an actor is" <|
                \_ ->
                    ( EngineActor.isCharacter (EngineActor.character 1000 "Delores")
                    , EngineActor.isCharacter (EngineActor.object 1000 "radio")
                    , EngineActor.isTrigger (EngineActor.trigger 3000 "alarm" Rect.zero)
                    )
                        |> Expect.equal ( True, False, True )
            , test "Game.init numbers the scenes' objects from 3000, in file order, in their scene, keeping their names; the objects scripts make come after them" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map
                            (\bank ->
                                let
                                    game =
                                        gameIn [ { bank | id = 2 } ]

                                    first =
                                        List.head bank.objects |> Maybe.map .name
                                in
                                ( game.nextObjectId - 3000 == List.length bank.objects
                                , Dict.get 3000 game.actors |> Maybe.map .name
                                , List.all (\actor -> actor.sceneId == Just 2) (Dict.values game.actors)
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
                                    showing name =
                                        Dict.values (gameIn [ { bank | id = 2 } ]).actors
                                            |> List.filter (\actor -> actor.name == name)
                                            |> List.map (EngineActor.animation >> Maybe.map .name)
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
                                Dict.size (gameIn [ { bank | id = 1 }, { bank | id = 2 } ]).actors
                                    |> Expect.equal (2 * List.length bank.objects)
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
                            { "names": ["near_foreground"], "parallax": 1.35, "zOrder": -2 }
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
                                    )
                                )
                            )
            , test "objects: a Prop entry has no usePosition/hotspot/useDirection at all, matching the verified field-shape table" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 1 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankRope" Prop (Vec2 271 120) Nothing Nothing Nothing (Just 62) [] Nothing)))
            , test "objects: a Spot entry has useDirection but no usePosition/hotspot -- not \"position-only\", and no zOrder either, matching Spot's own \"no rendering at all\"" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 3 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankTellerSpot" Spot (Vec2 306 84) Nothing Nothing (Just Front) Nothing [] Nothing)))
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
            , test "a close-up keeps its closeUp key; any other scene gets none" <|
                \_ ->
                    let
                        withCloseUp value =
                            String.replace "\"name\": \"Sample\",\n" ("\"name\": \"Sample\",\n    \"closeUp\": " ++ value ++ ",\n") roundTripSample

                        encoded =
                            Result.map (Codec.encodeToString 4 Scene.codec)
                    in
                    ( decode (withCloseUp "true") |> Result.map .isCloseUp
                    , decode (withCloseUp "true") |> encoded
                    , ( decode roundTripSample |> Result.map .isCloseUp
                      , decode (withCloseUp "false") |> encoded
                      )
                    )
                        |> Expect.equal ( Ok True, Ok (withCloseUp "true"), ( Ok False, Ok roundTripSample ) )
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
        , describe "codec: decodes a real, trimmed slice of delores/Bank.json (BankFixture -- see its own doc), lights and all" <|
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
                    Scene.void.id |> Expect.lessThan Scene.firstId
            , test "leaving it runs no exit" <|
                \_ ->
                    Scene.runExit Scene.void (Zak.init () [])
                        |> Zak.takeEffects
                        |> Tuple.first
                        |> Expect.equal []
            , test "isVoid tells it from a numbered scene" <|
                \_ ->
                    let
                        diner =
                            Scene.make "Diner"
                    in
                    [ Scene.isVoid Scene.void, Scene.isVoid { diner | id = Scene.firstId } ]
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
                                        Debug.log("Later.")
                                        return nil
                                    end
                                })
                                """

                        scene =
                            Scene.make "Diner" |> Scene.setZakBehavior value |> (\diner -> { diner | id = 3 })

                        ( changes, entered ) =
                            queuedBy (Scene.runEnter scene) state

                        loggedLater world =
                            Zak.takeEffects world |> Tuple.first |> List.filter ((==) (Zak.Log LogPrint "Later.")) |> List.length
                    in
                    ( ( List.member (Log LogPrint "Later.") changes, Zak.threadCount entered )
                    , ( Zak.hasThreads (Scene.sceneThreadsOwner 3) entered, loggedLater (Tuple.second (Zak.tick 1 entered)) )
                    )
                        |> Expect.equal ( ( False, 2 ), ( True, 1 ) )
            , test "entering starts the scene's music and ambience, global; entering another with the same music leaves it, and one with no ambience stops it" <|
                \_ ->
                    let
                        -- `define_scene` makes each scene a global.
                        state =
                            case
                                runPrepared (Zak.updateGame (\g -> { g | soundLengths = musicAndAmbience }))
                                    """
                                    define_scene("Diner", { music_pool = "town", ambient_sound = "ambients/inside.mp3" })
                                    define_scene("AStreet", { music_pool = "town" })
                                    return nil
                                    """
                            of
                                Ok ( _, defined ) ->
                                    defined

                                Err problem ->
                                    Debug.todo ("the scenes' setup failed: " ++ Debug.toString problem)

                        scenes =
                            [ "Diner", "AStreet" ]
                                |> List.filterMap (\name -> Zak.getGlobal name state |> Maybe.map (\value -> Scene.make name |> Scene.setZakBehavior value))

                        sounds =
                            List.foldl Scene.runEnter state scenes
                                |> Zak.game
                                |> .sounds

                        plays handle soundsNow =
                            Sound.isPlaying handle (Time.millisToPosix 0) soundsNow
                    in
                    -- The music (1) plays on, global; the ambience (2) was
                    -- started, then stopped; nothing else was started.
                    ( ( plays 1 sounds, plays 1 (Sound.stopLocal sounds) ), plays 2 sounds, Tuple.first (Sound.nextHandle sounds) )
                        |> Expect.equal ( ( True, True ), False, 3 )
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

                        entered =
                            Scene.runEnter scene state

                        left =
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
                    ( Tuple.first (queuedBy (Scene.runEnter scene) state), Tuple.first (queuedBy (Scene.runExit scene) state) )
                        |> Expect.equal ( [], [] )
            , test "a zakBehavior with an enter field runs it" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door):
                                        Debug.log("Something smells delicious.")
                                        return nil
                                    end
                                })
                                """

                        scene =
                            Scene.make "Diner"
                                |> Scene.setZakBehavior value

                        ( changes, _ ) =
                            queuedBy (Scene.runEnter scene) state
                    in
                    changes
                        |> Expect.equal [ Log LogPrint "Something smells delicious." ]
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
                            queuedBy (Scene.runExit scene) state
                    in
                    changes |> Expect.equal []
            , test "an enter raising an error is logged, and the game is still told" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                Game.on_entered_scene = function(scene):
                                    Debug.log("Entered.")
                                    return nil
                                end
                                return define_scene("Diner", {
                                    enter = function(self, from_door): return this_name_is_undefined end
                                })
                                """

                        scene =
                            Scene.make "Diner"
                                |> Scene.setZakBehavior value
                    in
                    case queuedBy (Scene.runEnter scene) state |> Tuple.first of
                        [ Log LogError message, Log LogPrint "Entered." ] ->
                            String.contains "is not defined" message |> Expect.equal True

                        other ->
                            Expect.fail ("expected the error, then the game's line, got: " ++ Debug.toString other)
            , test "the scene's own enter and exit run first, then the game's Game.on_entered_scene and on_exited_scene" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                Game.on_entered_scene = function(scene):
                                    Debug.log("Game: entered %s.", scene.name)
                                    return nil
                                end
                                Game.on_exited_scene = function(scene):
                                    Debug.log("Game: left %s.", scene.name)
                                    return nil
                                end
                                return define_scene("Diner", {
                                    name = "Diner",
                                    enter = function(self, from_door):
                                        Debug.log("Diner: enter.")
                                        return nil
                                    end,
                                    exit = function(self):
                                        Debug.log("Diner: exit.")
                                        return nil
                                    end
                                })
                                """

                        scene =
                            Scene.make "Diner" |> Scene.setZakBehavior value
                    in
                    ( Tuple.first (queuedBy (Scene.runEnter scene) state), Tuple.first (queuedBy (Scene.runExit scene) state) )
                        |> Expect.equal
                            ( [ Log LogPrint "Diner: enter.", Log LogPrint "Game: entered Diner." ]
                            , [ Log LogPrint "Diner: exit.", Log LogPrint "Game: left Diner." ]
                            )
            , test "runExit stops the threads Game.on_exited_scene starts too" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                Game.on_exited_scene = function(scene):
                                    Thread.start(function(): Thread.wait_for(10) end)
                                    return nil
                                end
                                return define_scene("Diner", {})
                                """

                        scene =
                            Scene.make "Diner" |> Scene.setZakBehavior value |> (\diner -> { diner | id = 3 })
                    in
                    Zak.threadCount (Scene.runExit scene state)
                        |> Expect.equal 0
            , test "a game that sets neither Game.on_entered_scene nor on_exited_scene still runs the scene's own, with nothing logged" <|
                \_ ->
                    case
                        Zak.run
                            """
                            return {
                                enter = function(self, from_door):
                                    Debug.log("Enter.")
                                    return nil
                                end,
                                exit = function(self):
                                    Debug.log("Exit.")
                                    return nil
                                end
                            }
                            """
                            (Zak.init DefineHelpersFixture.testGame GameNatives.natives)
                    of
                        Ok ( value, state ) ->
                            let
                                scene =
                                    Scene.make "Diner" |> Scene.setZakBehavior value
                            in
                            ( Tuple.first (queuedBy (Scene.runEnter scene) state), Tuple.first (queuedBy (Scene.runExit scene) state) )
                                |> Expect.equal ( [ Log LogPrint "Enter." ], [ Log LogPrint "Exit." ] )

                        Err error ->
                            Expect.fail (Debug.toString error)
            ]
        , describe "Scene.current()"
            [ test "is the table of the scene the player is in" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3) "let diner = define_scene(\"Diner\", {})\nreturn Scene.current() == diner"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (Bool True))
            , test "is nil in a scene no script defined" <|
                \_ ->
                    runWithStateResult "return Scene.current()"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok Nil)
            , test "is an error before the first scene is entered" <|
                \_ ->
                    runPrepared beforeAnyScene "return Scene.current()"
                        |> Expect.equal (Err (Problem "Scene.current: no scene has been entered yet"))
            ]
        , describe "Scene.size(scene) -- DeloresDev's roomSize"
            (let
                wideDiner =
                    Zak.updateGame
                        (\g ->
                            { g
                                | scenes =
                                    Zipper.map
                                        (\scene ->
                                            if scene.id == 3 then
                                                { scene | size = vec2 480 180 }

                                            else
                                                scene
                                        )
                                        g.scenes
                            }
                        )
             in
             [ test "is the whole scene's width and height, as { x, y }" <|
                \_ ->
                    runPrepared wideDiner "let size = Scene.size(define_scene(\"Diner\", {}))\nreturn String.format(\"%d %d\", [size.x, size.y])"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "480 180"))
             , test "anything but a scene is an error" <|
                \_ ->
                    runWithStateResult "return Scene.size(1)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Err (TypeError { expected = "a scene table (with an id field)", got = Number 1 }))
             ]
            )
        , describe "Scene.define(name, table) -- the engine's half of TWP's defineRoom" <|
            [ test "gives the table the scene's id and name, its objects' tables their ids, and binds the name as a global" <|
                \_ ->
                    runWithStateResult
                        """
                        let setup = function():
                            Scene.define("Diner", { radio = { _key = "radio" } })
                            return nil
                        end
                        setup()
                        return String.format("%d %s %d %d", [Diner._id, Diner._key, Diner.radio._id, Diner.radio._scene_id])
                        """
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "3 Diner 3001 3"))
            , test "an object of the scene the table doesn't define gets a table of its own, and can't be clicked" <|
                \_ ->
                    runWithStateResult
                        """
                        let diner = Scene.define("Diner", {})
                        return String.format("%s %d %d", [diner.hotDog1._key, diner.hotDog1._id, diner.hotDog1._scene_id])
                        """
                        |> Result.map
                            (\( value, state ) ->
                                ( value, Game.findActor 3000 (Zak.game state) |> Maybe.map EngineActor.isInteractive )
                            )
                        |> Expect.equal (Ok ( String "hotDog1 3000 3", Just False ))
            , test "a scene the game has no file for, and an object its scene doesn't have, are warned about; the name is bound all the same" <|
                \_ ->
                    runWithStateResult
                        """
                        Scene.define("Nowhere", { x = 1 })
                        Scene.define("Diner", { ghost = { _key = "ghost" } })
                        return Nowhere.x
                        """
                        |> Result.map (\( value, state ) -> ( value, warnings state ))
                        |> Expect.equal (Ok ( Number 1, [ "Nowhere has no scene data", "Diner.ghost has no object in the scene data" ] ))
            , test "a name that isn't a string, or a table that isn't a table, is a TypeError" <|
                \_ ->
                    ( runWithStateResult "return Scene.define(1, {})" |> Result.map Tuple.first
                    , runWithStateResult "return Scene.define(\"Diner\", 1)" |> Result.map Tuple.first
                    )
                        |> Expect.equal
                            ( Err (TypeError { expected = "String", got = Number 1 })
                            , Err (TypeError { expected = "a table", got = Number 1 })
                            )
            ]
        , describe "Scene.enter_from(door) -- the scene change, before the script's next line" <|
            [ test "the selected actor stands at the door's use position in its scene, facing away from it; the scene is current and the camera follows her" <|
                \_ ->
                    let
                        bankRadio actor =
                            if actor.id == 3100 then
                                EngineActor.setUsePlace (EngineActor.Fixed { position = vec2 120 60, facing = Left }) actor

                            else
                                actor
                    in
                    runPrepared (Zak.updateGame (\g -> { g | actors = Dict.map (\_ -> bankRadio) g.actors }))
                        """
                        let hero = define_actor("Delores", {})
                        Actor.select(hero)
                        Scene.enter_from({ _id = 3100 })
                        return nil
                        """
                        |> Result.map
                            (\( _, state ) ->
                                let
                                    game =
                                        Zak.game state

                                    bank =
                                        Zipper.current game.scenes
                                in
                                ( Game.findActor 1000 game |> Maybe.map (\hero -> ( hero.sceneId, hero.position, (EngineActor.save Dict.empty hero).direction ))
                                , bank.id
                                , game.camera == (Camera.init bank |> Camera.at (vec2 120 60) |> Camera.follow 1000)
                                )
                            )
                        |> Expect.equal (Ok ( Just ( Just 2, vec2 120 60, Just Right ), 2, True ))
            , test "the old scene's exit runs, then the new one's enter, which sees itself as the current scene" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3)
                        """
                        let diner = define_scene("Diner", {
                            exit = function(self):
                                Debug.log("exit")
                                return nil
                            end
                        })
                        let bank = define_scene("Bank", {
                            radio = define_object("radio", {}),
                            enter = function(self, from_door):
                                Debug.log("enter %s", Scene.current() == self)
                                return nil
                            end
                        })
                        let hero = define_actor("Delores", {})
                        Actor.select(hero)
                        Scene.enter_from(bank.radio)
                        return Scene.current() == bank
                        """
                        |> Result.map (\( isBank, state ) -> ( isBank, logged LogPrint state ))
                        |> Expect.equal (Ok ( Bool True, [ "exit", "enter true" ] ))
            , test "each character in the new scene enters it and starts blinking, after its enter; one elsewhere doesn't" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3)
                        """
                        let bank = define_scene("Bank", { radio = define_object("radio", {}) })
                        let hero = define_actor("Delores", {})
                        let willie = define_actor("Willie", {})
                        let sandy = define_actor("Sandy", {})
                        Actor.place(willie, bank, { x = 10, y = 10 })
                        let before = "_blink_thread" in willie
                        Actor.select(hero)
                        Scene.enter_from(bank.radio)
                        return String.format("%s %s %s %s", [String.from(before), String.from("_blink_thread" in hero), String.from("_blink_thread" in willie), String.from("_blink_thread" in sandy)])
                        """
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "false true true false"))
            , test "Actor.place into the current scene from elsewhere starts the actor blinking; moving within it doesn't start it again" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3)
                        """
                        let diner = define_scene("Diner", {})
                        let willie = define_actor("Willie", {})
                        Actor.place(willie, diner, { x = 10, y = 10 })
                        let first = willie._blink_thread
                        Actor.place(willie, diner, { x = 20, y = 10 })
                        return first == willie._blink_thread
                        """
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (Bool True))
            , test "an error in exit is logged, and the change goes on" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3)
                        """
                        let diner = define_scene("Diner", {
                            exit = function(self): return this_name_is_undefined end
                        })
                        let hero = define_actor("Delores", {})
                        Actor.select(hero)
                        Scene.enter_from({ _id = 3100 })
                        return nil
                        """
                        |> Result.map (\( _, state ) -> ( List.length (logged LogError state), (Zipper.current (Zak.game state).scenes).id ))
                        |> Expect.equal (Ok ( 1, 2 ))
            , test "a door in no scene is an error" <|
                \_ ->
                    runWithStateResult
                        """
                        let bank = define_scene("Bank", { radio = define_object("radio", {}) })
                        let door = define_actor("MainStreetDoor", {})
                        Actor.set_use_position(door, bank.radio)
                        let hero = define_actor("Delores", {})
                        Actor.select(hero)
                        return Scene.enter_from(door)
                        """
                        |> Expect.equal (Err (Problem "Scene.enter_from: the door MainStreetDoor is in no scene"))
            , test "it stops the current scene's threads right away, and keeps the actor's action, which carries on" <|
                \_ ->
                    let
                        runAs owner source world =
                            Zak.run source (Zak.setThreadOwner owner world)
                                |> Result.map Tuple.second
                                |> Result.mapError Zak.errorProblem
                    in
                    case
                        runWithStateResult
                            """
                            let setup = function():
                                define_scene("Diner", {})
                                return nil
                            end
                            setup()
                            let door = { _id = 3100 }
                            let hero = define_actor("Delores", {})
                            Actor.select(hero)
                            let ran = { scene = false, action = false }
                            return ran
                            """
                            |> Result.andThen
                                (\( ran, world ) ->
                                    DefineHelpersFixture.inScene 3 world
                                        |> runAs (Scene.sceneThreadsOwner 3) "Thread.start(function():\n    Thread.wait_for(10)\n    ran.scene = true\nend)"
                                        |> Result.andThen (runAs (EngineActor.actionThreadsOwner 1000) "Thread.start(function():\n    Thread.wait_for(10)\n    ran.action = true\nend)")
                                        |> Result.andThen (runAs (EngineActor.actionThreadsOwner 1000) "Scene.enter_from(door)")
                                        |> Result.map (Tuple.pair ran)
                                )
                    of
                        Ok ( ran, world ) ->
                            let
                                ( _, finished ) =
                                    Zak.tick 10 world
                            in
                            -- Left: the action's thread, and Delores's blinking, which
                            -- the new scene owns.
                            ( Zak.threadCount world, Zak.fields ran finished )
                                |> Expect.equal ( 2, Just (Dict.fromList [ ( "scene", Bool False ), ( "action", Bool True ) ]) )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "fails loudly if no actor has been selected yet -- a real error, not a silent no-op" <|
                \_ ->
                    runWithStateResult
                        """
                        let door = define_actor("MainStreetDoor", {})
                        return Scene.enter_from(door)
                        """
                        |> Expect.equal (Err (Problem "Scene.enter_from: no actor is selected yet (Actor.select)"))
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
        , describe "Scene.show(scene) -- the scene change with nobody moving" <|
            [ test "the scene is current, the camera parked at its center following nobody, and the selected actor stays where she was" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3)
                        """
                        let diner = define_scene("Diner", {})
                        let bank = define_scene("Bank", {})
                        let hero = define_actor("Delores", {})
                        Actor.place(hero, diner, { x = 10, y = 20 })
                        Actor.select(hero)
                        Scene.show(bank)
                        return nil
                        """
                        |> Result.map
                            (\( _, state ) ->
                                let
                                    game =
                                        Zak.game state

                                    bank =
                                        Zipper.current game.scenes
                                in
                                ( bank.id
                                , game.camera == Camera.init bank
                                , Game.findActor 1000 game |> Maybe.map (\hero -> ( hero.sceneId, hero.position ))
                                )
                            )
                        |> Expect.equal (Ok ( 2, True, Just ( Just 3, vec2 10 20 ) ))
            , test "a scene the selected actor is in: the camera snaps onto her and follows her, and input is on" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3)
                        """
                        let diner = define_scene("Diner", {})
                        let bank = define_scene("Bank", {})
                        let hero = define_actor("Delores", {})
                        Actor.place(hero, bank, { x = 300, y = 20 })
                        Actor.select(hero)
                        Scene.show(bank)
                        return nil
                        """
                        |> Result.map
                            (\( _, state ) ->
                                let
                                    bank =
                                        Zipper.current (Zak.game state).scenes
                                in
                                ( bank.id
                                , (Zak.game state).camera == (Camera.init bank |> Camera.at (vec2 300 20) |> Camera.follow 1000)
                                , Game.input state == Game.InputOn
                                )
                            )
                        |> Expect.equal (Ok ( 2, True, True ))
            , test "the old scene's exit runs, then the new one's enter, with no door, then its characters enter" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3)
                        """
                        let diner = define_scene("Diner", {
                            exit = function(self):
                                Debug.log("exit")
                                return nil
                            end
                        })
                        let bank = define_scene("Bank", {
                            enter = function(self, from_door):
                                Debug.log("enter %s %s", Scene.current() == self, from_door)
                                return nil
                            end
                        })
                        let willie = define_actor("Willie", {})
                        Actor.place(willie, bank, { x = 10, y = 10 })
                        Scene.show(bank)
                        return "_blink_thread" in willie
                        """
                        |> Result.map (\( blinking, state ) -> ( blinking, logged LogPrint state ))
                        |> Expect.equal (Ok ( Bool True, [ "exit", "enter true nil" ] ))
            , test "input is off while the selected actor is in another scene, and back on once she enters the one on screen" <|
                \_ ->
                    let
                        inputAfter source =
                            runPrepared (DefineHelpersFixture.inScene 3)
                                ("""
                                let diner = define_scene("Diner", {})
                                let bank = define_scene("Bank", {})
                                let hero = define_actor("Delores", {})
                                Actor.place(hero, diner, { x = 10, y = 20 })
                                Actor.select(hero)
                                Scene.show(bank)
                                """
                                    ++ source
                                    ++ "\nreturn nil"
                                )
                                |> Result.map (\( _, state ) -> Game.input state == Game.InputOn)
                    in
                    ( inputAfter "", inputAfter "Scene.enter_from(bank.radio)", inputAfter "Scene.show(diner)" )
                        |> Expect.equal ( Ok False, Ok True, Ok True )
            , test "a cover holds across it" <|
                \_ ->
                    runWithStateResult
                        """
                        Scene.fade_out()
                        Scene.show({ _id = 2 })
                        return nil
                        """
                        |> Result.map (\( _, state ) -> ( (Zipper.current (Zak.game state).scenes).id, SceneFx.coverAmount (Zak.game state).fx ))
                        |> Expect.equal (Ok ( 2, 1 ))
            , test "leaves the void scene, as Boot.zak's new_game() has to" <|
                \_ ->
                    runPrepared (Zak.updateGame (\g -> { g | scenes = Zipper.fromCons Scene.void (Zipper.toList g.scenes) })) "Scene.show({ _id = 1 })\nreturn nil"
                        |> Result.map (\( _, state ) -> Scene.isVoid (Zipper.current (Zak.game state).scenes))
                        |> Expect.equal (Ok False)
            , test "a scene the game doesn't have is an error" <|
                \_ ->
                    runWithStateResult "return Scene.show({ _id = 99 })"
                        |> Expect.equal (Err (Problem "the game has no scene with id 99"))
            , test "a value that isn't a scene is a TypeError" <|
                \_ ->
                    case runWithStateResult "return Scene.show(\"Bank\")" of
                        Err (TypeError _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.show()"
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 0 }))
            ]
        , describe "Game.leaveCloseUp -- ESC or the back button on a close-up" <|
            let
                -- Delores in the Diner (3), the Bank (2) on screen, a
                -- close-up if `closeUp`, then `source`, then ESC: whether
                -- the back button showed (`canLeaveCloseUp`), and the game
                -- after.
                escaped closeUp source =
                    runPrepared (DefineHelpersFixture.inScene 3 >> Zak.updateGame (\game -> { game | scenes = Zipper.map (\scene -> { scene | isCloseUp = closeUp && scene.id == 2 }) game.scenes }))
                        ("""
                        let diner = define_scene("Diner", {
                            enter = function(self, from_door):
                                Debug.log("enter Diner %s", from_door)
                                return nil
                            end
                        })
                        let bank = define_scene("Bank", {
                            exit = function(self):
                                Debug.log("exit Bank")
                                return nil
                            end
                        })
                        let hero = define_actor("Delores", {})
                        Actor.place(hero, diner, { x = 300, y = 20 })
                        Actor.select(hero)
                        Scene.show(bank)
                        """
                            ++ source
                            ++ "\nreturn nil"
                        )
                        |> Result.map (\( _, state ) -> ( Game.canLeaveCloseUp state, Game.leaveCloseUp state ))

                shownId =
                    Result.map (Tuple.mapSecond (\state -> (Zipper.current (Zak.game state).scenes).id))
            in
            [ test "shows the selected actor's scene: the close-up's exit, then her scene's enter with no door, the camera on her, input on" <|
                \_ ->
                    escaped True ""
                        |> Result.map
                            (\( canLeave, state ) ->
                                let
                                    diner =
                                        Zipper.current (Zak.game state).scenes
                                in
                                ( ( canLeave, diner.id )
                                , (Zak.game state).camera == (Camera.init diner |> Camera.at (vec2 300 20) |> Camera.follow 1000)
                                , ( Game.input state == Game.InputOn, logged LogPrint state )
                                )
                            )
                        |> Expect.equal (Ok ( ( True, 3 ), True, ( True, [ "exit Bank", "enter Diner nil" ] ) ))
            , test "a scene that isn't a close-up stays" <|
                \_ ->
                    escaped False ""
                        |> shownId
                        |> Expect.equal (Ok ( False, 2 ))
            , test "not during a cutscene" <|
                \_ ->
                    escaped True "Thread.start(function():\n    Cutscene.run(function():\n        Thread.wait_for(10)\n        return nil\n    end)\n    return nil\nend)"
                        |> shownId
                        |> Expect.equal (Ok ( False, 2 ))
            , test "not during a Thread.with_input_off block" <|
                \_ ->
                    escaped True "Thread.start(function():\n    Thread.with_input_off(function():\n        Thread.wait_for(10)\n        return nil\n    end)\n    return nil\nend)"
                        |> shownId
                        |> Expect.equal (Ok ( False, 2 ))
            ]
        , describe "Scene.start_thread(fn) -- a thread owned by the current scene, whoever starts it" <|
            let
                -- `Diner` as the current scene (id 3), Delores selected,
                -- `door` the Bank's radio, standing in for a door to the
                -- Bank (2), and `ran` recording which threads finished.
                setup =
                    runPrepared (DefineHelpersFixture.inScene 3)
                        """
                        let setup = function():
                            define_scene("Diner", {})
                            return nil
                        end
                        setup()
                        let door = { _id = 3100 }
                        let hero = define_actor("Delores", {})
                        Actor.select(hero)
                        let ran = { value = false }
                        return ran
                        """

                -- `source` run from a verb: as the actor's action.
                runAsAction source world =
                    Zak.run source (Zak.setThreadOwner (EngineActor.actionThreadsOwner 1000) world)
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
                        |> Result.map (\( ran, world ) -> ( ran, Zak.stopThreads (EngineActor.actionThreadsOwner 1000) world ))
                        |> Result.map (ranAfter 10)
                        |> Expect.equal (Ok (Just (Bool True)))
            , test "leaving the scene stops it" <|
                \_ ->
                    setup
                        |> Result.andThen (\( ran, world ) -> runAsAction startFromVerb world |> Result.map (Tuple.pair ran))
                        |> Result.andThen (\( ran, world ) -> runAsAction "Scene.enter_from(door)" world |> Result.map (Tuple.pair ran))
                        |> Result.map (ranAfter 10)
                        |> Expect.equal (Ok (Just (Bool False)))
            , test "right after Scene.enter_from it's the new scene's, so leaving that one stops it" <|
                \_ ->
                    setup
                        |> Result.andThen (\( ran, world ) -> runAsAction ("Scene.enter_from(door)\n" ++ startFromVerb) world |> Result.map (Tuple.pair ran))
                        |> Result.map (\( ran, world ) -> ( ran, ( Zak.hasThreads (Scene.sceneThreadsOwner 2) world, Scene.runExit (Scene.make "Bank" |> (\bank -> { bank | id = 2 })) world ) ))
                        |> Result.map (\( ran, ( owned, world ) ) -> ( owned, ranAfter 10 ( ran, world ) ))
                        |> Expect.equal (Ok ( True, Just (Bool False) ))
            , test "fails before the first scene is entered" <|
                \_ ->
                    runPrepared beforeAnyScene "return Scene.start_thread(function(): return nil end)"
                        |> Expect.equal (Err (Problem "Scene.start_thread: no scene has been entered yet"))
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.start_thread()"
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 0 }))
            ]
        , describe "Scene.fade_out, fade_in, blinds_down, blinds_up -- cover or reveal the screen in the game, at once with no time; fire-and-continue, a script waits out the duration itself via Thread.wait_for" <|
            [ test "with no time, covers the screen at once" <|
                \_ ->
                    runWithStateResult "Scene.fade_out()\nreturn nil"
                        |> Result.map (\( _, state ) -> SceneFx.coverAmount (Zak.game state).fx)
                        |> Expect.equal (Ok 1)
            , test "with a time, covers it over that time: nothing yet at the start" <|
                \_ ->
                    runWithStateResult "Scene.fade_out(1)\nreturn nil"
                        |> Result.map (\( _, state ) -> SceneFx.coverAmount (Zak.game state).fx)
                        |> Expect.equal (Ok 0)
            , test "blinds close and open too" <|
                \_ ->
                    let
                        coverAfter source =
                            runWithStateResult (source ++ "\nreturn nil")
                                |> Result.map (\( _, state ) -> SceneFx.coverAmount (Zak.game state).fx)
                    in
                    ( coverAfter "Scene.blinds_down()", coverAfter "Scene.blinds_down()\nScene.blinds_up()" )
                        |> Expect.equal ( Ok 1, Ok 0 )
            , test "reveals from where the screen is: a fade_in after an instant fade_out starts fully covered" <|
                \_ ->
                    runWithStateResult "Scene.fade_out()\nScene.fade_in(1.0)\nreturn nil"
                        |> Result.map (\( _, state ) -> SceneFx.coverAmount (Zak.game state).fx)
                        |> Expect.equal (Ok 1)
            , test "the screen stays covered through a scene change" <|
                \_ ->
                    runWithStateResult
                        """
                        let hero = define_actor("Delores", {})
                        Actor.select(hero)
                        Scene.fade_out()
                        Scene.enter_from({ _id = 3100 })
                        return nil
                        """
                        |> Result.map (\( _, state ) -> ( (Zipper.current (Zak.game state).scenes).id, SceneFx.coverAmount (Zak.game state).fx ))
                        |> Expect.equal (Ok ( 2, 1 ))
            , test "a negative time is a Problem" <|
                \_ ->
                    case runWithStateResult "return Scene.fade_out(-1)" of
                        Err (Problem message) ->
                            String.contains "Scene.fade_out" message |> Expect.equal True

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a non-number time argument is a TypeError, not a crash" <|
                \_ ->
                    case runWithStateResult "return Scene.blinds_down(\"fast\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a number (duration in seconds)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.blinds_down(1, 2)"
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 2 }))
            ]
        , describe "Scene.flash(color, time) -- flashes the screen, in the game" <|
            [ test "flashes the color, fading back in the time" <|
                \_ ->
                    runWithStateResult "Scene.flash(\"#80ffffff\", 0.5)\nreturn nil"
                        |> Result.map (\( _, state ) -> Just (Zak.game state).fx)
                        |> Expect.equal (Ok (Color.Extra.parse "#80ffffff" |> Maybe.map (\color -> SceneFx.flash color 0.5)))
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
        , describe "Scene.draw_text(at, text, options) -- draws a text over the scene on screen" <|
            let
                textsAfter source =
                    runPrepared (DefineHelpersFixture.inScene 3) source
                        |> Result.map (\( _, state ) -> (Zipper.current (Zak.game state).scenes).texts)

                problemFrom source =
                    case runPrepared (DefineHelpersFixture.inScene 3) source of
                        Err (Problem message) ->
                            message

                        other ->
                            "expected a Problem, got: " ++ Debug.toString other
            in
            [ test "at a point, with only the required options: black, left-aligned, unwrapped, unturned" <|
                \_ ->
                    textsAfter "Scene.draw_text({ x = 10, y = 20 }, \"Hi\", { font = \"Savior1\", size = 24 })\nreturn nil"
                        |> Expect.equal
                            (Ok
                                [ { at = vec2 10 20
                                  , pieces = [ { text = "Hi", color = Nothing } ]
                                  , font = "Savior1"
                                  , size = 24
                                  , color = Color.black
                                  , align = SceneText.Left
                                  , width = Nothing
                                  , rotation = 0
                                  }
                                ]
                            )
            , test "every option, and the markup parsed" <|
                \_ ->
                    textsAfter "Scene.draw_text({ x = 145, y = 70 }, \"a#{008000}b\", { font = \"Savior1\", size = 24, color = \"#ff0000\", align = \"center\", width = 400, rotation = -3.5 })\nreturn nil"
                        |> Result.map (List.map (\text -> ( text.pieces, ( text.color, text.align ), ( text.width, text.rotation ) )))
                        |> Expect.equal
                            (Ok
                                [ ( [ { text = "a", color = Nothing }, { text = "b", color = Just (Color.rgb255 0 128 0) } ]
                                  , ( Color.rgb255 255 0 0, SceneText.Center )
                                  , ( Just 400, -3.5 )
                                  )
                                ]
                            )
            , test "at an actor, where it is when called (with no costume, its position)" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3)
                        """
                        let diner = define_scene("Diner", {})
                        let hero = define_actor("Delores", {})
                        Actor.place(hero, diner, { x = 30, y = 40 })
                        Scene.draw_text(hero, "Hi", { font = "Savior1", size = 24 })
                        Actor.place(hero, diner, { x = 90, y = 90 })
                        return nil
                        """
                        |> Result.map (\( _, state ) -> List.map .at (Zipper.current (Zak.game state).scenes).texts)
                        |> Expect.equal (Ok [ vec2 30 40 ])
            , test "texts stack in the order they're drawn" <|
                \_ ->
                    textsAfter "Scene.draw_text({ x = 0, y = 0 }, \"one\", { font = \"F\", size = 8 })\nScene.draw_text({ x = 0, y = 0 }, \"two\", { font = \"F\", size = 8 })\nreturn nil"
                        |> Result.map (List.concatMap (.pieces >> List.map .text))
                        |> Expect.equal (Ok [ "one", "two" ])
            , test "leaving the scene clears its texts" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3)
                        """
                        let diner = define_scene("Diner", {})
                        let bank = define_scene("Bank", {})
                        Scene.draw_text({ x = 0, y = 0 }, "Hi", { font = "F", size = 8 })
                        Scene.show(bank)
                        return nil
                        """
                        |> Result.map (\( _, state ) -> Zipper.toList (Zak.game state).scenes |> List.concatMap .texts)
                        |> Expect.equal (Ok [])
            , test "before any scene is entered, it's a Problem" <|
                \_ ->
                    case runPrepared beforeAnyScene "return Scene.draw_text({ x = 0, y = 0 }, \"Hi\", { font = \"F\", size = 8 })" of
                        Err (Problem message) ->
                            String.contains "no scene" message |> Expect.equal True

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a missing required option is a Problem naming it" <|
                \_ ->
                    problemFrom "return Scene.draw_text({ x = 0, y = 0 }, \"Hi\", { size = 8 })"
                        |> Expect.equal "Scene.draw_text: the font option is required"
            , test "an option it doesn't know is a Problem naming it" <|
                \_ ->
                    problemFrom "return Scene.draw_text({ x = 0, y = 0 }, \"Hi\", { font = \"F\", size = 8, colour = \"#000000\" })"
                        |> String.contains "unknown option colour"
                        |> Expect.equal True
            , test "bad markup is a Problem" <|
                \_ ->
                    problemFrom "return Scene.draw_text({ x = 0, y = 0 }, \"#{red}Hi\", { font = \"F\", size = 8 })"
                        |> Expect.equal "Scene.draw_text: not a #{rrggbb} color: #{red}"
            , test "bad option values are TypeErrors" <|
                \_ ->
                    [ "{ font = \"\", size = 8 }"
                    , "{ font = \"F\", size = 0 }"
                    , "{ font = \"F\", size = 8, color = \"black\" }"
                    , "{ font = \"F\", size = 8, align = \"middle\" }"
                    , "{ font = \"F\", size = 8, width = -1 }"
                    , "{ font = \"F\", size = 8, rotation = \"left\" }"
                    ]
                        |> List.map
                            (\options ->
                                case runPrepared (DefineHelpersFixture.inScene 3) ("return Scene.draw_text({ x = 0, y = 0 }, \"Hi\", " ++ options ++ ")") of
                                    Err (TypeError _) ->
                                        True

                                    _ ->
                                        False
                            )
                        |> Expect.equal (List.repeat 6 True)
            , test "at that's neither an actor nor a point is a TypeError" <|
                \_ ->
                    case runPrepared (DefineHelpersFixture.inScene 3) "return Scene.draw_text({ x = 0 }, \"Hi\", { font = \"F\", size = 8 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor, an object or a { x, y } point" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a text that isn't a string is a TypeError" <|
                \_ ->
                    case runPrepared (DefineHelpersFixture.inScene 3) "return Scene.draw_text({ x = 0, y = 0 }, 42, { font = \"F\", size = 8 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a text string" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runPrepared (DefineHelpersFixture.inScene 3) "return Scene.draw_text({ x = 0, y = 0 }, \"Hi\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 2 }))
            ]
        , describe "Scene.set_ambient_light(scene, color) -- changes the scene's ambient light in the game" <|
            [ test "the scene's ambient light becomes the color" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nScene.set_ambient_light(diner, \"#97b3a5\")\nreturn nil"
                        |> Result.map (\( _, state ) -> sceneIn 3 state |> Maybe.map (.lighting >> .ambient))
                        |> Expect.equal (Ok (Just (Color.rgb255 0x97 0xB3 0xA5)))
            , test "an object of the scene isn't a scene: an error" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_ambient_light(diner.radio, \"#97b3a5\")"
                        |> Expect.equal (Err (Problem "the game has no scene with id 3001"))
            , test "a table with no id is a TypeError" <|
                \_ ->
                    case runWithStateResult "return Scene.set_ambient_light({}, \"#97b3a5\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a scene table (with an id field)" expected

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
        , describe "Scene.set_light_enabled(scene, id, enabled) -- switches one of the scene's lights in the game" <|
            [ test "the light with that id turns off" <|
                \_ ->
                    runPrepared withLamp "let diner = define_scene(\"Diner\", {})\nScene.set_light_enabled(diner, 2, false)\nreturn nil"
                        |> Result.map (\( _, state ) -> sceneIn 3 state |> Maybe.map (.lighting >> .lights >> List.map .on))
                        |> Expect.equal (Ok (Just [ False ]))
            , test "an id the scene has no light for changes nothing" <|
                \_ ->
                    runPrepared withLamp "let diner = define_scene(\"Diner\", {})\nScene.set_light_enabled(diner, 5, false)\nreturn nil"
                        |> Result.map (\( _, state ) -> sceneIn 3 state |> Maybe.map (.lighting >> .lights >> List.map .on))
                        |> Expect.equal (Ok (Just [ True ]))
            , test "an object of the scene isn't a scene: an error" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_light_enabled(diner.radio, 2, true)"
                        |> Expect.equal (Err (Problem "the game has no scene with id 3001"))
            , test "a fractional or negative id is a Problem" <|
                \_ ->
                    [ "1.5", "-1" ]
                        |> List.map
                            (\id ->
                                case runWithStateResult ("let diner = define_scene(\"Diner\", {})\nreturn Scene.set_light_enabled(diner, " ++ id ++ ", true)") of
                                    Err (Problem _) ->
                                        True

                                    _ ->
                                        False
                            )
                        |> Expect.equal [ True, True ]
            , test "a non-number id is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_light_enabled(diner, \"2\", true)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a light id (a number)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a non-boolean state is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_light_enabled(diner, 2, 1)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a boolean" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.set_light_enabled(2, true)"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 2 }))
            ]
        , describe "Scene.enable_light(scene, id) / Scene.disable_light(scene, id)" <|
            [ test "disable_light turns the light off, enable_light back on" <|
                \_ ->
                    [ "Scene.disable_light(diner, 2)", "Scene.disable_light(diner, 2)\nScene.enable_light(diner, 2)" ]
                        |> List.map
                            (\calls ->
                                runPrepared withLamp ("let diner = define_scene(\"Diner\", {})\n" ++ calls ++ "\nreturn nil")
                                    |> Result.map (\( _, state ) -> sceneIn 3 state |> Maybe.map (.lighting >> .lights >> List.map .on))
                            )
                        |> Expect.equal [ Ok (Just [ False ]), Ok (Just [ True ]) ]
            , test "an error names the function called" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.disable_light(diner, 1.5)"
                        |> Expect.equal (Err (Problem "Scene.disable_light: not a light id: 1.5"))
            , test "they take the scene and the id only" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.enable_light(diner, 2, true)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 3 }))
            ]
        , describe "Scene.set_layer_visible(scene, layer, visible) -- shows or hides one of the scene's layers in the game" <|
            [ test "the layer is hidden, with a warning for a layer number the scene has none for" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nScene.set_layer_visible(diner, -1, false)\nreturn nil"
                        |> Result.map (\( _, state ) -> ( sceneIn 3 state |> Maybe.map (.hiddenLayers >> Set.toList), warnings state ))
                        |> Expect.equal (Ok ( Just [ -1 ], [ "Scene.set_layer_visible: Diner has no layer -1 (its layers: 0)" ] ))
            , test "an object of the scene isn't a scene: an error" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_layer_visible(diner.radio, -1, true)"
                        |> Expect.equal (Err (Problem "the game has no scene with id 3001"))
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
        , describe "Scene.show_layer(scene, layer) / Scene.hide_layer(scene, layer)" <|
            [ test "hide_layer hides the layer, show_layer shows it again; the warning names the function called" <|
                \_ ->
                    [ "Scene.hide_layer(diner, -1)", "Scene.hide_layer(diner, -1)\nScene.show_layer(diner, -1)" ]
                        |> List.map
                            (\calls ->
                                runWithStateResult ("let diner = define_scene(\"Diner\", {})\n" ++ calls ++ "\nreturn nil")
                                    |> Result.map (\( _, state ) -> ( sceneIn 3 state |> Maybe.map (.hiddenLayers >> Set.toList), List.take 1 (warnings state) ))
                            )
                        |> Expect.equal
                            [ Ok ( Just [ -1 ], [ "Scene.hide_layer: Diner has no layer -1 (its layers: 0)" ] )
                            , Ok ( Just [], [ "Scene.hide_layer: Diner has no layer -1 (its layers: 0)" ] )
                            ]
            , test "they take the scene and the layer only" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.hide_layer(diner, -1, false)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 3 }))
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
                    { zOrder = zOrder, parallax = Vec2 1 1, mesh = WebGL.triangles [] }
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
        , describe "objects on parallax layers (the sky's stars, the Vista's valley)"
            (let
                entry name position zOrder layer =
                    { name = name
                    , kind = Default
                    , position = position
                    , usePosition = Nothing
                    , hotspot = Just { x = -10, y = -10, width = 20, height = 20 }
                    , useDirection = Nothing
                    , zOrder = Just zOrder
                    , animations = []
                    , layer = layer
                    }

                vista =
                    Scene.make "Vista"

                -- A tower on the valley, which scrolls at half the
                -- background's speed sideways, and a fence on the
                -- background, further back than the tower by its own zOrder.
                valley =
                    { vista
                        | id = 2
                        , size = vec2 900 180
                        , layers = [ LayerEntry [ "sky" ] (vec2 0.25 1) 3, LayerEntry [ "valley" ] (vec2 0.5 1) 2 ]
                        , objects = [ entry "tower" (vec2 300 50) 10 (Just 2), entry "fence" (vec2 420 50) 150 Nothing ]
                    }

                -- The camera's translation is (240, 0), so the valley has
                -- moved 120 px: the tower is drawn 180 px from the screen's
                -- left edge, where the background shows x = 420.
                gameAt scene =
                    Game.init (Zipper.singleton scene) (Camera.init { pixelScale = 4, size = vec2 900 180 } |> Camera.at (vec2 400 90)) Dict.empty

                named name game =
                    Dict.values game.actors |> List.filter (\actor -> actor.name == name) |> List.head
             in
             [ test "the layers' bands, back to front: the sky, the valley, the background, then the foregrounds" <|
                \_ ->
                    [ -2, 0, 3, -1, 2 ]
                        |> List.sortBy Scene.layerBand
                        |> Expect.equal [ 3, 2, 0, -1, -2 ]
             , test "an object on a layer is drawn after that layer's art, and before the layer in front of it" <|
                \_ ->
                    let
                        tower =
                            gameAt valley |> named "tower"
                    in
                    ( Maybe.map EngineActor.sceneLayerOf tower
                    , ( Scene.layerBand 2, Scene.layerArtOrder ) < ( Scene.layerBand 2, EngineActor.objectZOrder 10 )
                    , ( Scene.layerBand 2, EngineActor.objectZOrder 10 ) < ( Scene.layerBand 0, Scene.layerArtOrder )
                    )
                        |> Expect.equal ( Just 2, True, True )
             , test "a layer's parallax, per axis; the background and a layer the scene doesn't have move with the camera" <|
                \_ ->
                    [ Scene.layerParallax 2 valley, Scene.layerParallax 0 valley, Scene.layerParallax 7 valley ]
                        |> Expect.equal [ vec2 0.5 1, vec2 1 1, vec2 1 1 ]
             , test "an object is drawn with its layer's share of the camera's move" <|
                \_ ->
                    let
                        game =
                            gameAt valley
                    in
                    [ "tower", "fence" ]
                        |> List.filterMap (\name -> named name game |> Maybe.map (\actor -> Game.cameraOffsetFor actor game))
                        |> Expect.equal [ vec2 120 0, vec2 240 0 ]
             , test "under the cursor: the tower where it's drawn; the fence, on the background, wins where both are" <|
                \_ ->
                    let
                        game =
                            gameAt valley

                        nameAt point =
                            Game.findActorUnderCursor point game |> Maybe.map .name
                    in
                    -- Background x 300 (screen x 60) is where the tower's
                    -- data puts it, but nothing is drawn there; background
                    -- x 420 (screen x 180) is both the tower's art and the
                    -- fence.
                    ( nameAt (vec2 300 50), nameAt (vec2 420 50) )
                        |> Expect.equal ( Nothing, Just "fence" )
             , test "with the fence gone, the cursor over the tower's art finds the tower" <|
                \_ ->
                    Game.findActorUnderCursor (vec2 420 50) (gameAt { valley | objects = List.take 1 valley.objects })
                        |> Maybe.map .name
                        |> Expect.equal (Just "tower")
             , test "Scene.actor_at's point is the background's for every layer, as TWP's findObjectAt ignores parallax" <|
                \_ ->
                    let
                        game =
                            gameAt { valley | objects = List.take 1 valley.objects }
                    in
                    ( Game.findActorAt (vec2 300 50) game |> Maybe.map .name, Game.findActorAt (vec2 420 50) game )
                        |> Expect.equal ( Just "tower", Nothing )
             , test "an object on a hidden layer can't be found" <|
                \_ ->
                    Game.findActorUnderCursor (vec2 420 50) (gameAt { valley | objects = List.take 1 valley.objects, hiddenLayers = Set.singleton 2 })
                        |> Expect.equal Nothing
             , test "a warning for an object on a layer the scene doesn't have" <|
                \_ ->
                    Scene.objectLayerWarnings { valley | objects = valley.objects ++ [ entry "moon" (vec2 0 0) 0 (Just 7) ] }
                        |> Expect.equal [ "moon: Vista has no layer 7 (its layers: 0, 2, 3)" ]
             ]
            )
        , describe "Scene.set_walkbox_enabled(scene, name, enabled) -- enables or disables one of the scene's walkboxes in the game" <|
            [ test "the walkbox is disabled, with a warning for a name the scene has no walkbox for" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nScene.set_walkbox_enabled(diner, \"jail_door\", false)\nreturn nil"
                        |> Result.map (\( _, state ) -> ( sceneIn 3 state |> Maybe.map (.disabledWalkboxes >> Set.toList), warnings state ))
                        |> Expect.equal (Ok ( Just [ "jail_door" ], [ "Scene.set_walkbox_enabled: Diner has no walkbox named \"jail_door\" (none of its walkboxes has a name)" ] ))
            , test "an object of the scene isn't a scene: an error" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_walkbox_enabled(diner.radio, \"jail_door\", true)"
                        |> Expect.equal (Err (Problem "the game has no scene with id 3001"))
            , test "a walkbox numbered instead of named is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_walkbox_enabled(diner, 2, true)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a walkbox name" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a non-boolean state is a TypeError" <|
                \_ ->
                    case runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.set_walkbox_enabled(diner, \"jail_door\", 1)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a boolean" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithStateResult "return Scene.set_walkbox_enabled(\"jail_door\", true)"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 2 }))
            ]
        , describe "Scene.enable_walkbox(scene, name) / Scene.disable_walkbox(scene, name)" <|
            [ test "disable_walkbox disables the walkbox, enable_walkbox enables it again; the warning names the function called" <|
                \_ ->
                    [ "Scene.disable_walkbox(diner, \"jail_door\")", "Scene.disable_walkbox(diner, \"jail_door\")\nScene.enable_walkbox(diner, \"jail_door\")" ]
                        |> List.map
                            (\calls ->
                                runWithStateResult ("let diner = define_scene(\"Diner\", {})\n" ++ calls ++ "\nreturn nil")
                                    |> Result.map (\( _, state ) -> ( sceneIn 3 state |> Maybe.map (.disabledWalkboxes >> Set.toList), List.take 1 (warnings state) ))
                            )
                        |> Expect.equal
                            [ Ok ( Just [ "jail_door" ], [ "Scene.disable_walkbox: Diner has no walkbox named \"jail_door\" (none of its walkboxes has a name)" ] )
                            , Ok ( Just [], [ "Scene.disable_walkbox: Diner has no walkbox named \"jail_door\" (none of its walkboxes has a name)" ] )
                            ]
            , test "they take the scene and the name only" <|
                \_ ->
                    runWithStateResult "let diner = define_scene(\"Diner\", {})\nreturn Scene.enable_walkbox(diner, \"jail_door\", true)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 3 }))
            ]
        , describe "enableWalkbox / walkboxWarning"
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
                        |> List.map (\scene -> ( Set.toList scene.disabledWalkboxes, List.length scene.walkRegions ))
             in
             [ test "every walkbox starts enabled, and the doorway joins the office and the jail in one region" <|
                \_ -> inOffice scenes |> Expect.equal [ ( [], 1 ) ]
             , test "disabling the doorway cuts the jail off: two regions" <|
                \_ ->
                    scenes
                        |> Scene.enableWalkbox 5 "jail_door" False
                        |> inOffice
                        |> Expect.equal [ ( [ "jail_door" ], 2 ) ]
             , test "enabling it again joins them back, and leaves the current scene alone" <|
                \_ ->
                    scenes
                        |> Scene.enableWalkbox 5 "jail_door" False
                        |> Scene.enableWalkbox 5 "jail_door" True
                        |> (\result -> ( inOffice result, Zipper.current result |> .name ))
                        |> Expect.equal ( [ ( [], 1 ) ], "SheriffsOffice" )
             , test "disabling one that's already disabled changes nothing" <|
                \_ ->
                    let
                        disabled =
                            Scene.enableWalkbox 5 "jail_door" False scenes
                    in
                    Scene.enableWalkbox 5 "jail_door" False disabled
                        |> Expect.equal disabled
             , test "another scene's walkboxes are left alone" <|
                \_ ->
                    scenes
                        |> Scene.enableWalkbox 3 "jail_door" False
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
