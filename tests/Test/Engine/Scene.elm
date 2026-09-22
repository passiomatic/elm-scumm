module Test.Engine.Scene exposing (suite)

import AltMath.Vector2 exposing (Vec2)
import Codec
import Dict
import Engine exposing (WorldChange(..))
import Engine.Actor as EngineActor
import Engine.Animation exposing (Animation)
import Engine.Direction exposing (Direction(..))
import Engine.Helpers
import Engine.Natives as Natives
import Engine.Scene as Scene exposing (LayerEntry, ObjectEntry, ObjectKind(..), Scene)
import Engine.Walkbox exposing (Walkbox)
import Engine.Geometry as Geometry exposing (Rect)
import Expect
import Json.Decode
import Test exposing (Test, describe, test)
import Test.Engine.BankFixture as BankFixture
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Zak.Interpreter as I
import Zak.Runtime exposing (State, Value)


decode : String -> Result String Scene
decode input =
    Codec.decodeString Scene.codec input
        |> Result.mapError Json.Decode.errorToString


{-| A fresh world seeded with both `Engine.Natives.natives` (`_create_actor`/
`_register_global`, needed by `define_scene`'s own Zak body) and
`Engine.Actor.natives` (`say_line`, so an `enter`/`exit` body can actually
queue an effect) -- used by the `runEnter`/`runExit` tests below, moved
here from the now-deleted `Test.Room`. `define_scene`/`define_object`
themselves are real Zak source now (`Game/SystemHelpers.zak`),
imported here via `DefineHelpersFixture`'s hand-synced mirror (`elm-test`
can't fetch the real file the way `Main.elm` does).
-}
runWithState : String -> ( Value, State )
runWithState source =
    let
        ( env, state0 ) =
            I.initialWorld (Dict.union Natives.natives EngineActor.natives)

        state1 =
            case
                I.importSource "ActorHelpers.zak" DefineHelpersFixture.actorHelpersSource state0
                    |> Result.andThen (\( _, s ) -> I.importSource "SystemHelpers.zak" DefineHelpersFixture.systemHelpersSource s)
            of
                Ok ( _, s ) ->
                    s

                Err err ->
                    Debug.todo ("DefineHelpersFixture failed to import: " ++ Debug.toString err)
    in
    case I.runIncremental env state1 source of
        Ok result ->
            result

        Err err ->
            Debug.todo ("test script failed to run: " ++ Debug.toString err)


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
                            { "name": "wallClock", "kind": "Default", "hotspot": {"x": -14, "y": -12, "width": 27, "height": 25}, "position": {"x": 218, "y": 149}, "usePosition": {"x": -4, "y": -79}, "useDirection": "Back", "zOrder": 142, "animations": [{"name": "closed", "frames": ["bank_clock3", "bank_clock2", "bank_clock1"]}, {"name": "open", "frames": ["bank_clock1", "bank_clock2", "bank_clock3"]}] },
                            { "name": "bankRope", "kind": "Prop", "position": {"x": 271, "y": 120}, "zOrder": 62 },
                            { "name": "triggerTest", "kind": "Trigger", "hotspot": {"x": 127, "y": -33, "width": 107, "height": 18}, "position": {"x": 160, "y": 90}, "usePosition": {"x": 185, "y": -30}, "useDirection": "Front", "zOrder": 90 },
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
                                        (Just (Rect -14 -12 27 25))
                                        (Just Back)
                                        (Just 142)
                                        [ Animation "Bank" "closed" Nothing Nothing [ "bank_clock3", "bank_clock2", "bank_clock1" ] [] False
                                        , Animation "Bank" "open" Nothing Nothing [ "bank_clock1", "bank_clock2", "bank_clock3" ] [] False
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
            , test "walkboxes' polygon decodes straight into points -- Engine.Walkbox.codec itself does the parsing now, not a separate step" <|
                \_ ->
                    decode sample
                        |> Result.map .walkboxes
                        |> Expect.equal (Ok [ Walkbox Nothing [ Vec2 266 75, Vec2 363 75 ] ])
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
        , describe "codec: decodes a real, trimmed slice of Game/Bank.json (BankFixture -- see its own doc), lights and all" <|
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
                                    (Just (Rect -14 -12 27 25))
                                    (Just Back)
                                    (Just 142)
                                    [ Animation "Bank" "closed" Nothing Nothing [ "bank_clock3", "bank_clock2", "bank_clock1" ] [] False
                                    , Animation "Bank" "open" Nothing Nothing [ "bank_clock1", "bank_clock2", "bank_clock3" ] [] False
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
        , describe "make / parseScaling (Engine.Room and Engine.Scene have converged onto this one type -- see Scene.elm's own doc)" <|
            [ test "make defaults enter/exit to no-op closures and zakBehavior to Nothing -- real behavior is attached later, by id" <|
                \_ ->
                    let
                        scene =
                            Scene.make "Diner"
                    in
                    Expect.all
                        [ \_ -> scene.enter "$Hero" |> Expect.equal []
                        , \_ -> scene.exit "$Hero" |> Expect.equal []
                        , \_ -> scene.zakBehavior |> Expect.equal Nothing
                        ]
                        ()
            , test "decoding a real scene defaults enter/exit/zakBehavior the same way make does -- they aren't in the JSON at all" <|
                \_ ->
                    decode BankFixture.json
                        |> Result.map (\scene -> ( scene.enter "$Hero", scene.zakBehavior ))
                        |> Expect.equal (Ok ( [], Nothing ))
            , test "parseScaling: two \"<scale>@<y>\" strings become minScale/minY/maxScale/maxY, sorted by y regardless of source order -- no flip anymore, the JSON is expected to already be normalized top-down at conversion time (scripts/convert_wimpy.py)" <|
                \_ ->
                    Scene.parseScaling [ ".80@98", "1.304@166" ]
                        |> Expect.equal { minScale = 0.8, minY = 98, maxScale = 1.304, maxY = 166 }
            , test "parseScaling: more than two scaling points still resolves to the smallest/largest y, not the first two encountered" <|
                \_ ->
                    Scene.parseScaling [ "1.2@180", "1.0@122", ".85@102" ]
                        |> Expect.equal { minScale = 0.85, minY = 102, maxScale = 1.2, maxY = 180 }
            , test "parseScaling: no scaling data at all falls back to a flat 1.0 scale, not a crash" <|
                \_ ->
                    Scene.parseScaling []
                        |> Expect.equal { minScale = 1, minY = 0, maxScale = 1, maxY = 0 }
            , test "scaleAt: below the range clamps to minScale, not extrapolated" <|
                \_ ->
                    Scene.scaleAt { minScale = 1.304, minY = 14, maxScale = 0.8, maxY = 82 } 0
                        |> Expect.within (Expect.Absolute 0.0001) 1.304
            , test "scaleAt: above the range clamps to maxScale, not extrapolated" <|
                \_ ->
                    Scene.scaleAt { minScale = 1.304, minY = 14, maxScale = 0.8, maxY = 82 } 200
                        |> Expect.within (Expect.Absolute 0.0001) 0.8
            , test "scaleAt: the exact midpoint interpolates linearly" <|
                \_ ->
                    Scene.scaleAt { minScale = 1.304, minY = 14, maxScale = 0.8, maxY = 82 } 48
                        |> Expect.within (Expect.Absolute 0.0001) ((1.304 + 0.8) / 2)
            , test "scaleAt: minY == maxY (parseScaling's own no-data fallback) returns minScale, not a division by zero" <|
                \_ ->
                    Scene.scaleAt { minScale = 1, minY = 0, maxScale = 1, maxY = 0 } 42
                        |> Expect.within (Expect.Absolute 0.0001) 1
            , test "scaleAt fed Diner's own real parsed curve, at its two real calibration points (already top-down, as committed in Diner.json) -- a direct, evidenced regression check" <|
                \_ ->
                    let
                        curve =
                            Scene.parseScaling [ "1.304@166", ".80@98" ]
                    in
                    Expect.all
                        [ \_ -> Scene.scaleAt curve 166 |> Expect.within (Expect.Absolute 0.0001) 1.304
                        , \_ -> Scene.scaleAt curve 98 |> Expect.within (Expect.Absolute 0.0001) 0.8
                        ]
                        ()
            ]
        , describe "runEnter / runExit (Zak-first, Elm-closure fallback -- moved here from the now-deleted Test.Room)" <|
            [ test "no zakBehavior at all -- falls back to the room's own Elm enter closure" <|
                \_ ->
                    let
                        ( _, state ) =
                            runWithState "return 1"

                        room =
                            Scene.make "Diner"
                                |> Scene.setEnterScript (\actorId -> [ ActorSay actorId "elm enter" ])

                        ( changes, _ ) =
                            Scene.runEnter room "$Hero" state
                    in
                    changes |> Expect.equal [ ActorSay "$Hero" "elm enter" ]
            , test "no zakBehavior at all -- falls back to the room's own Elm exit closure" <|
                \_ ->
                    let
                        ( _, state ) =
                            runWithState "return 1"

                        room =
                            Scene.make "Diner"
                                |> Scene.setExitScript (\actorId -> [ ActorSay actorId "elm exit" ])

                        ( changes, _ ) =
                            Scene.runExit room "$Hero" state
                    in
                    changes |> Expect.equal [ ActorSay "$Hero" "elm exit" ]
            , test "a zakBehavior with an enter field runs it instead of the Elm closure" <|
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

                        room =
                            Scene.make "Diner"
                                |> Scene.setEnterScript (\actorId -> [ ActorSay actorId "elm enter" ])
                                |> Scene.setZakBehavior value

                        ( changes, _ ) =
                            Scene.runEnter room "$Hero" state
                    in
                    changes |> Expect.equal [ ActorSay "Diner" "Something smells delicious." ]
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
                                |> Scene.setExitScript (\actorId -> [ ActorSay actorId "elm exit" ])
                                |> Scene.setZakBehavior value

                        ( changes, _ ) =
                            Scene.runExit room "$Hero" state
                    in
                    changes |> Expect.equal [ ActorSay "$Hero" "elm exit" ]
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
        , describe "actorZOrder (see Engine.Actor.Main's own AnimationFrame refresh -- confirmed against real engines/twp source, 'actors typically have a sort order of their Y position')" <|
            [ test "reuses objectZOrder's own formula/offset, not a separate scheme" <|
                \_ ->
                    Scene.actorZOrder 180 100 |> Expect.equal (Scene.objectZOrder (180 - 100))
            , test "an actor at the very back of a room keys under every real object zOrder for that room's own height (holds up to roomHeight; real zOrder never exceeds it in practice -- Diner's own real range is 44-168, well under its 180 height)" <|
                \_ ->
                    let
                        key =
                            Scene.actorZOrder 180 0
                    in
                    List.range 1 179
                        |> List.map Scene.objectZOrder
                        |> List.all (\objectKey -> key < objectKey)
                        |> Expect.equal True
            , test "an actor at the very front of any room (y = roomHeight) keys at or above every real object" <|
                \_ ->
                    let
                        key =
                            Scene.actorZOrder 180 180
                    in
                    List.range 1 200
                        |> List.map Scene.objectZOrder
                        |> List.all (\objectKey -> key >= objectKey)
                        |> Expect.equal True
            , test "Diner's own real numbers: an actor at Dave's authored spot (y = 104) draws behind kitchen (zOrder 74)" <|
                \_ ->
                    Scene.actorZOrder 180 104 |> Expect.lessThan (Scene.objectZOrder 74)
            , test "Diner's own real numbers: an actor further into the room (y = 150) draws in front of kitchen (zOrder 74)" <|
                \_ ->
                    Scene.actorZOrder 180 150 |> Expect.greaterThan (Scene.objectZOrder 74)
            ]
        ]
