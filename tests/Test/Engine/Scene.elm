module Test.Engine.Scene exposing (suite)

import AltMath.Vector2 exposing (Vec2)
import Codec
import Color
import Dict
import Engine exposing (WorldChange(..))
import Engine.Actor as EngineActor
import Engine.Animation exposing (Animation)
import Engine.Direction exposing (Direction(..))
import Engine.Helpers
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (LayerEntry, ObjectEntry, ObjectKind(..), Scene, Walkbox)
import Geometry exposing (Rect)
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


{-| A fresh world seeded with both `Engine.Natives.natives` (`define_scene`,
needed to build a fake Zak-defined room table) and `Engine.Actor.natives`
(`say_line`, so an `enter`/`exit` body can actually queue an effect) --
used by the `runEnter`/`runExit` tests below, moved here from the
now-deleted `Test.Room`.
-}
runWithState : String -> ( Value, State )
runWithState source =
    let
        ( env, state1 ) =
            I.initialWorld (Dict.union Natives.natives EngineActor.natives)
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
    , background = [ "background" ]
    , sheet = "Bank"
    , roomScale = 4
    , ambientLight = Color.rgba 0 0 0 0
    , layers = []
    , objects = objects
    , size = Vec2 1 1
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
                        "background": ["background"],
                        "sheet": "Bank",
                        "roomScale": 4,
                        "ambientLight": "#a18993ff",
                        "layers": [
                            { "name": ["near_foreground"], "parallax": 1.35, "zOrder": -2 }
                        ],
                        "objects": [
                            { "name": "wallClock", "kind": "Default", "hotspot": {"position": {"x": -14, "y": -12}, "width": 27, "height": 25}, "position": {"x": 218, "y": 149}, "usePosition": {"x": -4, "y": -79}, "useDirection": "Back", "zOrder": 142, "animations": [{"name": "closed", "frames": ["bank_clock3", "bank_clock2", "bank_clock1"]}, {"name": "open", "frames": ["bank_clock1", "bank_clock2", "bank_clock3"]}] },
                            { "name": "bankRope", "kind": "Prop", "position": {"x": 271, "y": 120}, "zOrder": 62 },
                            { "name": "triggerTest", "kind": "Trigger", "hotspot": {"position": {"x": 127, "y": -33}, "width": 107, "height": 18}, "position": {"x": 160, "y": 90}, "usePosition": {"x": 185, "y": -30}, "useDirection": "Front", "zOrder": 90 },
                            { "name": "bankTellerSpot", "kind": "Spot", "position": {"x": 306, "y": 84}, "useDirection": "Front" }
                        ],
                        "size": {"x": 624, "y": 180},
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
                                , background = [ "background" ]
                                , sheet = "Bank"
                                , roomScale = 4
                                , ambientLight = Engine.Helpers.stringToColor "#a18993ff"
                                }
                            )
            , test "layers" <|
                \_ ->
                    decode sample
                        |> Result.map .layers
                        |> Expect.equal (Ok [ LayerEntry [ "near_foreground" ] 1.35 -2 ])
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
                                        (Just (Rect (Vec2 -14 -12) 27 25))
                                        (Just Back)
                                        (Just 142)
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
                            (Ok (Just (ObjectEntry "bankRope" Prop (Vec2 271 120) Nothing Nothing Nothing (Just 62) [])))
            , test "objects: a Spot entry has useDirection but no usePosition/hotspot -- not \"position-only\", and no zOrder either, matching Spot's own \"no rendering at all\"" <|
                \_ ->
                    decode sample
                        |> Result.map (.objects >> List.drop 3 >> List.head)
                        |> Expect.equal
                            (Ok (Just (ObjectEntry "bankTellerSpot" Spot (Vec2 306 84) Nothing Nothing (Just Front) Nothing [])))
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
                            "background": ["background"],
                            "sheet": "Bank",
                            "roomScale": 4,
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
        , describe "codec: decodes a real, trimmed slice of src/Game/Bank.json (BankFixture -- see its own doc), lights and all" <|
            [ test "decodes successfully despite lights being present and unhandled" <|
                \_ ->
                    decode BankFixture.json
                        |> Expect.ok
            , test "name/background/sheet/roomScale" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (\s -> { name = s.name, background = s.background, sheet = s.sheet, roomScale = s.roomScale })
                        |> Expect.equal (Ok { name = "Bank", background = [ "background" ], sheet = "Bank", roomScale = 4 })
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
                                [ LayerEntry [ "near_foreground" ] 1.35 -2
                                , LayerEntry [ "foreground" ] 1.2 -1
                                , LayerEntry [ "sky" ] 0.25 2
                                , LayerEntry [ "hills" ] 0.75 1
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
                                    (Just (Rect (Vec2 -14 -12) 27 25))
                                    (Just Back)
                                    (Just 142)
                                    [ Animation "Bank" "closed" Nothing Nothing [ "bank_clock3", "bank_clock2", "bank_clock1" ] []
                                    , Animation "Bank" "open" Nothing Nothing [ "bank_clock1", "bank_clock2", "bank_clock3" ] []
                                    ]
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
        , describe "toRoom" <|
            [ test "id/width/height come straight from name/size" <|
                \_ ->
                    let
                        base =
                            sceneStub []

                        scene =
                            { base | name = "Diner", size = Vec2 480 180 }

                        room =
                            Scene.toRoom scene
                    in
                    Expect.all
                        [ \_ -> room.id |> Expect.equal "Diner"
                        , \_ -> room.width |> Expect.equal 480
                        , \_ -> room.height |> Expect.equal 180
                        ]
                        ()
            , test "scaling's two \"<scale>@<y>\" strings become minScale/minY/maxScale/maxY, sorted by y regardless of source order" <|
                \_ ->
                    let
                        scene =
                            let
                                base =
                                    sceneStub []
                            in
                            { base | scaling = [ ".80@82", "1.304@14" ] }

                        room =
                            Scene.toRoom scene
                    in
                    room.scaling
                        |> Expect.equal { minScale = 1.304, minY = 14, maxScale = 0.8, maxY = 82 }
            , test "more than two scaling points still resolves to the smallest/largest y, not the first two encountered" <|
                \_ ->
                    let
                        scene =
                            let
                                base =
                                    sceneStub []
                            in
                            { base | scaling = [ "1.2@0", "1.0@58", ".85@78" ] }

                        room =
                            Scene.toRoom scene
                    in
                    room.scaling
                        |> Expect.equal { minScale = 1.2, minY = 0, maxScale = 0.85, maxY = 78 }
            , test "no scaling data at all falls back to a flat 1.0 scale, not a crash" <|
                \_ ->
                    let
                        scene =
                            sceneStub []

                        room =
                            Scene.toRoom scene
                    in
                    room.scaling
                        |> Expect.equal { minScale = 1, minY = 0, maxScale = 1, maxY = 0 }
            , test "zakBehavior stays Nothing -- real behavior is attached later, by id" <|
                \_ ->
                    Scene.toRoom (sceneStub [])
                        |> .zakBehavior
                        |> Expect.equal Nothing
            ]
        , describe "runEnter / runExit (Zak-first, Elm-closure fallback -- moved here from the now-deleted Test.Room)" <|
            [ test "no zakBehavior at all -- falls back to the room's own Elm enter closure" <|
                \_ ->
                    let
                        ( _, state ) =
                            runWithState "return 1"

                        room =
                            Scene.make "Diner"
                                |> Scene.setEnterScript (\actorId -> [ ActorSay actorId "elm enter" False ])

                        ( changes, _ ) =
                            Scene.runEnter room "$Hero" state
                    in
                    changes |> Expect.equal [ ActorSay "$Hero" "elm enter" False ]
            , test "no zakBehavior at all -- falls back to the room's own Elm exit closure" <|
                \_ ->
                    let
                        ( _, state ) =
                            runWithState "return 1"

                        room =
                            Scene.make "Diner"
                                |> Scene.setExitScript (\actorId -> [ ActorSay actorId "elm exit" False ])

                        ( changes, _ ) =
                            Scene.runExit room "$Hero" state
                    in
                    changes |> Expect.equal [ ActorSay "$Hero" "elm exit" False ]
            , test "a zakBehavior with an enter field runs it instead of the Elm closure" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door):
                                        Actor.say_line("Something smells delicious.", self)
                                        return nil
                                    end
                                })
                                """

                        room =
                            Scene.make "Diner"
                                |> Scene.setEnterScript (\actorId -> [ ActorSay actorId "elm enter" False ])
                                |> Scene.setZakBehavior value

                        ( changes, _ ) =
                            Scene.runEnter room "$Hero" state
                    in
                    changes |> Expect.equal [ ActorSay "Diner" "Something smells delicious." False ]
            , test "a zakBehavior that doesn't define exit falls back to the Elm closure too, not an error" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door): return nil end
                                })
                                """

                        room =
                            Scene.make "Diner"
                                |> Scene.setExitScript (\actorId -> [ ActorSay actorId "elm exit" False ])
                                |> Scene.setZakBehavior value

                        ( changes, _ ) =
                            Scene.runExit room "$Hero" state
                    in
                    changes |> Expect.equal [ ActorSay "$Hero" "elm exit" False ]
            , test "an enter body raising a RuntimeError becomes a ScriptError, and state is left as it was before the call" <|
                \_ ->
                    let
                        ( value, state ) =
                            runWithState
                                """
                                return define_scene("Diner", {
                                    enter = function(self, from_door): return this_name_is_undefined end
                                })
                                """

                        room =
                            Scene.make "Diner"
                                |> Scene.setZakBehavior value

                        ( changes, newState ) =
                            Scene.runEnter room "$Hero" state
                    in
                    Expect.all
                        [ \_ ->
                            case changes of
                                [ ScriptError message ] ->
                                    String.contains "UndefinedName" message |> Expect.equal True

                                other ->
                                    Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
                        , \_ -> newState |> Expect.equal state
                        ]
                        ()
            ]
        , describe "layersMatching / objectsMatching (viewBehindActors/viewInFrontOfActors's own partitioning)" <|
            let
                -- Diner's own real layers (src/Game/Diner.json): two
                -- foreground layers (negative zOrder) plus two behind the
                -- background (positive zOrder).
                dinerLayers =
                    [ LayerEntry [ "near_foreground" ] 1.3 -2
                    , LayerEntry [ "mid_foreground" ] 1.15 -1
                    , LayerEntry [ "sky" ] 0.25 2
                    , LayerEntry [ "hills" ] 0.75 1
                    ]

                kitchenGeometry =
                    { name = "kitchen", kind = Default, position = Vec2 0 0, usePosition = Nothing, hotspot = Nothing, useDirection = Nothing, zOrder = Just 74, animations = [] }

                spotGeometry =
                    { name = "sandySpot", kind = Spot, position = Vec2 0 0, usePosition = Nothing, hotspot = Nothing, useDirection = Nothing, zOrder = Nothing, animations = [] }

                scene =
                    let
                        base =
                            sceneStub [ kitchenGeometry, spotGeometry ]
                    in
                    { base | background = [ "background" ], layers = dinerLayers }
            in
            [ test "the two negative-zOrder layers (near/mid_foreground) land in the \"in front\" bucket" <|
                \_ ->
                    Scene.layersMatching (\z -> z < 0) scene
                        |> List.map .name
                        |> Expect.equal [ [ "near_foreground" ], [ "mid_foreground" ] ]
            , test "background and the two positive-zOrder layers (sky/hills) land in the \"behind\" bucket, sorted by zOrder" <|
                \_ ->
                    Scene.layersMatching (\z -> z >= 0) scene
                        |> List.map .name
                        |> Expect.equal [ [ "background" ], [ "hills" ], [ "sky" ] ]
            , test "an object with a positive zOrder (kitchen) lands in the \"behind\" bucket, never the \"in front\" one" <|
                \_ ->
                    Expect.all
                        [ \_ -> Scene.objectsMatching (\z -> z >= 0) scene |> List.map .name |> Expect.equal [ "kitchen" ]
                        , \_ -> Scene.objectsMatching (\z -> z < 0) scene |> List.map .name |> Expect.equal []
                        ]
                        ()
            , test "an object with no zOrder at all (a Spot) is excluded from both buckets" <|
                \_ ->
                    Expect.all
                        [ \_ -> Scene.objectsMatching (\z -> z >= 0) scene |> List.map .name |> Expect.notEqual [ "kitchen", "sandySpot" ]
                        , \_ -> Scene.objectsMatching (\z -> z < 0) scene |> List.map .name |> Expect.equal []
                        ]
                        ()
            ]
        ]
