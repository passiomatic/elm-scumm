module Test.Engine.Actor exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Color
import Dict
import Engine
import Engine.Rect exposing (Rect)
import Engine.Actor as Actor exposing (Actor)
import Engine.Motor as Motor
import Engine.Animation as Animation exposing (Animation, Content(..), Layer, Playback(..))
import Engine.Direction exposing (Direction(..))
import Engine.Natives as Natives
import Engine.Scene as Scene
import Engine.Sound as Sound
import Expect
import List.Zipper as Zipper
import Set
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Time
import Test.Engine.HostEffects exposing (HostEffect, hostEffects)
import Zak exposing (Error, Problem(..), Value(..), World)
import Engine.Script exposing (Game)
import Engine.Script.Actor as ScriptActor


{-| A minimal `Layer` for `visibleLayers` tests -- only `name` varies per
test, everything else is irrelevant to that function's own filtering
logic (it never reads `fps`/`frames`/`offsets`/`triggers`).
-}
testLayer : String -> Layer
testLayer name =
    { name = name, flags = Nothing, fps = Nothing, frames = [], offsets = [], triggers = [] }


{-| A fresh world seeded with both `Engine.Actor.natives` (the natives
under test) and `Engine.Natives.natives` (`_create_actor`/
`_register_global`, needed by `define_actor`'s own Zak body) -- via
`initialWorld`/`runIncremental`, not `run`, since these tests need to
inspect the queued effects (`Zak.takeEffects`) afterward, not just a script's own return
value. `define_actor` itself is real Zak source now
(`Game/ActorHelpers.zak`), imported here via `DefineHelpersFixture`'s
hand-synced mirror (`elm-test` can't fetch the real file the way
`Main.elm` does) -- needed to build a fake actor argument for
`say_line`/`walk_to`.
-}
runWithState : String -> Result Problem ( Value, World Game )
runWithState =
    runWithNatives (Natives.natives ++ ScriptActor.natives ++ Sound.natives)


{-| `runWithState` plus the `Scene.*` and `Sound.*` natives, for the door
tests (`exit_scene_from_door` calls `Scene.enter_from`, and opening and
closing play a sound).
-}
runWithScene : String -> Result Problem ( Value, World Game )
runWithScene =
    runWithNatives (Natives.natives ++ ScriptActor.natives ++ Scene.natives ++ Sound.natives)


{-| The walk effects a script queued (`walk_to_position`/`walk_to_object`),
leaving out the ones `define_actor`/`define_scene` queue themselves.
-}
walkToEffects : String -> Result Problem (List HostEffect)
walkToEffects source =
    runWithState source
        |> Result.map (\( _, state ) -> List.filter (\e -> e.name == "walk_to_position" || e.name == "walk_to_object") (hostEffects state))


runWithNatives : List ( String, Zak.Native Game ) -> String -> Result Problem ( Value, World Game )
runWithNatives natives source =
    let
        state0 =
            (Zak.init DefineHelpersFixture.emptyGame natives |> DefineHelpersFixture.seedScenes)

        state1 =
            DefineHelpersFixture.loadHelpers state0
    in
    Zak.run source state1 |> Result.mapError Zak.errorProblem



suite : Test
suite =
    describe "Engine.Actor (say_line/shut_up/walk_to/play_animation/set_costume/place_at -- queue an Effect, never touch the game directly; every native is actor-first, matching Array/Table's own \"structure first\" convention)"
        [ describe "Actor.say_line(actor, text)" <|
            [ test "queues a say_line effect naming the actor's id and the text" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.say_line(taylor, "Hi there!")
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            -- define_actor above also queues its own create_actor effect
                            -- (Engine.Natives.defineActor) -- filtered out here since this
                            -- test is only about say_line's own effect.
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible") (hostEffects state)
                                |> Expect.equal [ { name = "say_line", args = [ Number 1000, String "Hi there!" ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "several lines go into one effect, nil lines dropped" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nActor.say_line(taylor, \"One\", nil, \"Two\", \"Three\")\nreturn nil"
                        |> Result.map (Tuple.second >> hostEffects >> List.filter (\e -> e.name == "say_line"))
                        |> Expect.equal (Ok [ { name = "say_line", args = [ Number 1000, String "One", String "Two", String "Three" ] } ])
            , test "only nil lines queue nothing" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nActor.say_line(taylor, nil, nil)\nreturn nil"
                        |> Result.map (Tuple.second >> hostEffects >> List.filter (\e -> e.name == "say_line"))
                        |> Expect.equal (Ok [])
            , test "an array of lines says its items, as TWP's sayLine takes them" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nActor.say_line(taylor, [\"One\", nil, \"Two\"])\nreturn nil"
                        |> Result.map (Tuple.second >> hostEffects >> List.filter (\e -> e.name == "say_line"))
                        |> Expect.equal (Ok [ { name = "say_line", args = [ Number 1000, String "One", String "Two" ] } ])
            , test "wrong line type" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.say_line(taylor, 1)"
                        |> Expect.equal (Err (TypeError { expected = "String or nil", got = Number 1 }))
            , test "a wrong type after a good line is still an error" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.say_line(taylor, \"Hi\", true)"
                        |> Expect.equal (Err (TypeError { expected = "String or nil", got = Bool True }))
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.say_line({ health = 100 }, \"Hi\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.say_line(\"Hi\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "talkColor (DeloresDev's base_actor.talkColor())" <|
            [ test "the actor table's talk_color" <|
                \_ ->
                    talkColorOf "return define_actor(\"Taylor\", { talk_color = \"#ff000080\" })"
                        |> Expect.equal (Ok (Color.rgba 1 0 0 (128 / 255)))
            , test "white without one" <|
                \_ ->
                    talkColorOf "return { }"
                        |> Expect.equal (Ok Color.white)
            ]
        , describe "Actor.shut_up()" <|
            [ test "queues a shut_up effect with no arguments" <|
                \_ ->
                    case runWithState "Actor.shut_up()\nreturn nil" of
                        Ok ( _, state ) ->
                            (hostEffects state) |> Expect.equal [ { name = "shut_up", args = [] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.shut_up(1)"
                        |> Expect.equal (Err (WrongArgCount { expected = 0, got = 1 }))
            ]
        , describe "Actor.walk_to(actor, target)" <|
            [ test "queues a walk_to effect naming the actor's id and the target's x/y" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.walk_to(taylor, { x = 10, y = 20 })
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            -- define_actor above also queues its own create_actor effect --
                            -- filtered out here, this test is only about walk_to's own effect.
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible") (hostEffects state)
                                |> Expect.equal [ { name = "walk_to_position", args = [ Number 1000, Number 10, Number 20 ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a target table missing x/y is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.walk_to(taylor, { nope = 1 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "a { x, y } position, or an object or actor table (a direction only goes with a position)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a direction after a position goes into the walk_to_position effect" <|
                \_ ->
                    walkToEffects
                        """
                        let taylor = define_actor("Taylor", {})
                        Actor.walk_to(taylor, { x = 10, y = 20 }, "Back")
                        return nil
                        """
                        |> Expect.equal (Ok [ { name = "walk_to_position", args = [ Number 1000, Number 10, Number 20, String "Back" ] } ])
            , test "an object target queues walk_to_object with both ids -- resolved later, from the live actors" <|
                \_ ->
                    walkToEffects
                        """
                        let taylor = define_actor("Taylor", {})
                        let diner = define_scene("Diner", { radio = define_object("radio", {}) })
                        Actor.walk_to(taylor, diner.radio)
                        return nil
                        """
                        |> Expect.equal (Ok [ { name = "walk_to_object", args = [ Number 1000, Number 3001 ] } ])
            , test "an actor target queues walk_to_object too" <|
                \_ ->
                    walkToEffects
                        """
                        let taylor = define_actor("Taylor", {})
                        let rob = define_actor("Rob", {})
                        Actor.walk_to(taylor, rob)
                        return nil
                        """
                        |> Expect.equal (Ok [ { name = "walk_to_object", args = [ Number 1000, Number 1001 ] } ])
            , test "a direction with an object target is a TypeError: it only goes with a position" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", {})
                            let rob = define_actor("Rob", {})
                            return Actor.walk_to(taylor, rob, "Back")
                            """
                    of
                        Err (TypeError _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an unknown direction is a TypeError" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", {})
                            return Actor.walk_to(taylor, { x = 1, y = 2 }, "Up")
                            """
                    of
                        Err (TypeError { got }) ->
                            Expect.equal (String "Up") got

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.walk_to({ x = 1, y = 2 })"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Actor.play_animation(actor, animation, loop=false) -- unifies what used to be play_animation/loop_animation, now that Zak has real default-argument support" <|
            [ test "queues a play_animation effect naming the actor's id and the animation name, loop defaulting to false" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.play_animation(taylor, "kick_back")
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            -- define_actor above also queues its own create_actor effect --
                            -- filtered out here, this test is only about play_animation's own effect.
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible") (hostEffects state)
                                |> Expect.equal [ { name = "play_animation", args = [ Number 1000, String "kick_back", Bool False ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an explicit third argument sets loop = true" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.play_animation(taylor, "flip_coin_front", true)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible") (hostEffects state)
                                |> Expect.equal [ { name = "play_animation", args = [ Number 1000, String "flip_coin_front", Bool True ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "wrong second argument type" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.play_animation(taylor, 1)"
                        |> Expect.equal (Err (TypeError { expected = "String", got = Number 1 }))
            , test "wrong third argument type" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.play_animation(taylor, \"kick_back\", 1)"
                        |> Expect.equal (Err (TypeError { expected = "Bool", got = Number 1 }))
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.play_animation({ health = 100 }, \"kick_back\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count (too few)" <|
                \_ ->
                    runWithState "return Actor.play_animation(\"kick_back\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 1 }))
            , test "wrong argument count (too many)" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.play_animation(taylor, \"kick_back\", true, 1)"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 4 }))
            ]
        , describe "Actor.set_state(object, state, instant=false) / Actor.state(object) -- DeloresDev's objectState" <|
            [ test "queues a set_state effect naming the object's id and the state, instant defaulting to false" <|
                \_ ->
                    case
                        runWithState
                            """
                            let door = define_object("door", {})
                            door._id = 3002
                            Actor.set_state(door, "open")
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            (hostEffects state)
                                |> Expect.equal [ { name = "set_state", args = [ Number 3002, String "open", Bool False ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an explicit third argument sets instant = true" <|
                \_ ->
                    case
                        runWithState
                            """
                            let door = define_object("door", {})
                            door._id = 3002
                            Actor.set_state(door, "open", true)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            (hostEffects state)
                                |> Expect.equal [ { name = "set_state", args = [ Number 3002, String "open", Bool True ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "wrong third argument type" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3002\nreturn Actor.set_state(door, \"open\", 1)"
                        |> Expect.equal (Err (TypeError { expected = "Bool", got = Number 1 }))
            , test "an object argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_state({ name = \"door\" }, \"open\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "Actor.state reads a state set in the same call at once, as DeloresDev's objectState does" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3002\nActor.set_state(door, \"open\")\nreturn Actor.state(door)"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "open"))
            , test "Actor.state reads the engine-stamped state" <|
                \_ ->
                    runWithState "return Actor.state({ _state = \"open\" })"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "open"))
            ]
        , describe "Actor.set_visible(object, visible) -- TWP's setVisible, DeloresDev's actorHidden/objectHidden" <|
            [ test "queues a set_visible effect naming the object's id" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3002\nActor.set_visible(door, false)\nreturn nil"
                        |> Result.map (Tuple.second >> hostEffects)
                        |> Expect.equal (Ok [ { name = "set_visible", args = [ Number 3002, Bool False ] } ])
            , test "wrong second argument type" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3002\nreturn Actor.set_visible(door, 1)"
                        |> Expect.equal (Err (TypeError { expected = "Bool", got = Number 1 }))
            , test "an object argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_visible({ name = \"door\" }, false)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3002\nreturn Actor.set_visible(door)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Actor.set_interactive(object, interactive) / Actor.is_interactive(object) -- DeloresDev's objectTouchable" <|
            [ test "queues a set_interactive effect naming the object's id" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3002\nActor.set_interactive(door, false)\nreturn nil"
                        |> Result.map (Tuple.second >> hostEffects)
                        |> Expect.equal (Ok [ { name = "set_interactive", args = [ Number 3002, Bool False ] } ])
            , test "wrong second argument type" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3002\nreturn Actor.set_interactive(door, 1)"
                        |> Expect.equal (Err (TypeError { expected = "Bool", got = Number 1 }))
            , test "an object argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_interactive({ name = \"door\" }, false)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "let door = define_object(\"door\", {})\ndoor._id = 3002\nreturn Actor.set_interactive(door)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            , test "Actor.is_interactive on a table with no id is a TypeError: it reads the actor in the game, not a field (Test.Actor)" <|
                \_ ->
                    case runWithState "return Actor.is_interactive({ _is_interactive = false })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            ]
        , describe "Actor.set_offset(object, { x, y }, time = 0, curve = LINEAR) -- DeloresDev's objectOffset and objectOffsetTo" <|
            [ test "with no time, queues an instant set_offset effect naming the object's id" <|
                \_ ->
                    runWithState "let fireball = define_object(\"fireball\", {})\nfireball._id = 3002\nActor.set_offset(fireball, { x = 20, y = -3 })\nreturn nil"
                        |> Result.map (Tuple.second >> hostEffects)
                        |> Expect.equal (Ok [ { name = "set_offset", args = [ Number 3002, Number 20, Number -3, Number 0, String "linear" ] } ])
            , test "with a time and a curve, queues a slide" <|
                \_ ->
                    runWithState "let door = define_object(\"jailDoor\", {})\ndoor._id = 3002\nActor.set_offset(door, { x = -58, y = 0 }, 1.2, EASE_IN)\nreturn nil"
                        |> Result.map (Tuple.second >> hostEffects)
                        |> Expect.equal (Ok [ { name = "set_offset", args = [ Number 3002, Number -58, Number 0, Number 1.2, String "ease_in" ] } ])
            , test "with a time and no curve, the slide is linear" <|
                \_ ->
                    runWithState "let rat = define_object(\"rat\", {})\nrat._id = 3002\nActor.set_offset(rat, { x = 1, y = -1 }, 0.2)\nreturn nil"
                        |> Result.map (Tuple.second >> hostEffects)
                        |> Expect.equal (Ok [ { name = "set_offset", args = [ Number 3002, Number 1, Number -1, Number 0.2, String "linear" ] } ])
            , test "a negative time is a Problem" <|
                \_ ->
                    case runWithState "let door = define_object(\"jailDoor\", {})\ndoor._id = 3002\nreturn Actor.set_offset(door, { x = -58, y = 0 }, -1)" of
                        Err (Problem _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a curve name it doesn't know is a Problem" <|
                \_ ->
                    case runWithState "let door = define_object(\"jailDoor\", {})\ndoor._id = 3002\nreturn Actor.set_offset(door, { x = -58, y = 0 }, 1.2, \"swing\")" of
                        Err (Problem _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected a Problem, got: " ++ Debug.toString other)
            , test "a time that isn't a number is a TypeError" <|
                \_ ->
                    case runWithState "let door = define_object(\"jailDoor\", {})\ndoor._id = 3002\nreturn Actor.set_offset(door, { x = -58, y = 0 }, EASE_IN)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a time in seconds" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a curve that isn't a name is a TypeError" <|
                \_ ->
                    case runWithState "let door = define_object(\"jailDoor\", {})\ndoor._id = 3002\nreturn Actor.set_offset(door, { x = -58, y = 0 }, 1.2, 3)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "a curve (LINEAR, EASE_IN, EASE_OUT or EASE_INOUT)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an offset without x and y is a TypeError" <|
                \_ ->
                    case runWithState "let fireball = define_object(\"fireball\", {})\nfireball._id = 3002\nreturn Actor.set_offset(fireball, { x = 20 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an { x, y } offset" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an object argument with no id field is a TypeError" <|
                \_ ->
                    case runWithState "return Actor.set_offset({ name = \"fireball\" }, { x = 1, y = 2 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "let fireball = define_object(\"fireball\", {})\nfireball._id = 3002\nreturn Actor.set_offset(fireball)"
                        |> Expect.equal (Err (WrongArgCount { expected = 4, got = 1 }))
            ]
        , describe "Doors: define_object with is_door = true (Game/SystemHelpers.zak's _base_door, ported from _initObject's door_verbs and exitRoomFromDoor)" <|
            let
                -- Two paired doors and a selected actor. `street`'s
                -- `_state` is set by hand where a test needs it, the way
                -- the engine stamps it (`Engine.Actor.stampActor`).
                setup =
                    """
                    let delores = define_actor("Delores", {})
                    Actor.select(delores)
                    let doors = {}
                    doors.street = define_object("street_door", { name = "door", is_door = true, verb_use_desc = "Leave the Diner", to_door = function(): return doors.diner end })
                    doors.diner = define_object("diner_door", { name = "door", is_door = true, to_door = function(): return doors.street end })
                    doors.street._id = 3010
                    doors.diner._id = 3011
                    """

                run body =
                    runWithScene (setup ++ body)

                doorEffects state =
                    List.filter (\e -> List.member e.name [ "set_state", "enter_scene", "walk_forward", "sound_play" ]) (hostEffects state)

                returns body =
                    run body |> Result.map Tuple.first
            in
            [ test "a door starts closed, opened by default, and closes behind itself" <|
                \_ ->
                    returns "return String.format(\"%s %s %s\", [doors.street.initial_state, doors.street.default_verb, String.from(doors.street.autoclose)])"
                        |> Expect.equal (Ok (String "closed verb_open true"))
            , test "what a door sets itself wins over the base, verbs included" <|
                \_ ->
                    runWithScene "let d = define_object(\"d\", { is_door = true, autoclose = false, verb_open = function(self, noun2 = nil): return \"mine\" end })\nreturn String.format(\"%s %s\", [String.from(d.autoclose), d.verb_open(d)])"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "false mine"))
            , test "an object that isn't a door is left as it was" <|
                \_ ->
                    runWithScene "let o = define_object(\"o\", { name = \"menu\" })\nreturn Table.contains(o, \"verb_open\")"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (Bool False))
            , test "opening a closed door opens its pair too, plays the door sound, and both default to use" <|
                \_ ->
                    case run "doors.street.verb_open(doors.street)\nreturn String.format(\"%s %s\", [doors.street.default_verb, doors.diner.default_verb])" of
                        Ok ( value, state ) ->
                            ( value, doorEffects state )
                                |> Expect.equal
                                    ( String "verb_use verb_use"
                                    , [ { name = "set_state", args = [ Number 3010, String "open", Bool False ] }
                                      , { name = "set_state", args = [ Number 3011, String "open", Bool False ] }
                                      , { name = "sound_play", args = [ Number 1, String "event:/objects/doors/door_open", Bool False, Nil ] }
                                      ]
                                    )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a door's own state_change runs when its pair opens it from the other side, and sees the new state" <|
                \_ ->
                    returns "let seen = []\ndoors.diner.state_change = function(self):\n    Array.push(seen, Actor.state(self))\n    return nil\nend\ndoors.street.verb_open(doors.street)\nreturn String.join(seen, \",\")"
                        |> Expect.equal (Ok (String "open"))
            , test "a door's own state_change runs when it closes itself too" <|
                \_ ->
                    returns "let seen = []\ndoors.street._state = \"open\"\ndoors.street.state_change = function(self):\n    Array.push(seen, Actor.state(self))\n    return nil\nend\ndoors.street.verb_close(doors.street)\nreturn String.join(seen, \",\")"
                        |> Expect.equal (Ok (String "closed"))
            , test "a no_animation door starts in its default state, defaults to use, and can't be opened or closed" <|
                \_ ->
                    runWithScene "let d = define_object(\"d\", { is_door = true, no_animation = true })\nreturn String.format(\"%s %s %s %s\", [d.initial_state, d.default_verb, String.from(d.verb_ok_open(d)), String.from(d.verb_ok_use(d))])"
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "default verb_use false true"))
            , test "opening an already open door changes nothing" <|
                \_ ->
                    run "doors.street._state = \"open\"\ndoors.street.verb_open(doors.street)\nreturn nil"
                        |> Result.map (Tuple.second >> doorEffects)
                        |> Expect.equal (Ok [])
            , test "closing an open door closes its pair too, plays the door sound, and both default to open" <|
                \_ ->
                    case run "doors.street._state = \"open\"\ndoors.street.verb_close(doors.street)\nreturn String.format(\"%s %s\", [doors.street.default_verb, doors.diner.default_verb])" of
                        Ok ( value, state ) ->
                            ( value, doorEffects state )
                                |> Expect.equal
                                    ( String "verb_open verb_open"
                                    , [ { name = "set_state", args = [ Number 3010, String "closed", Bool False ] }
                                      , { name = "set_state", args = [ Number 3011, String "closed", Bool False ] }
                                      , { name = "sound_play", args = [ Number 1, String "event:/objects/doors/door_close", Bool False, Nil ] }
                                      ]
                                    )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a door's own door_sound plays instead of the default one" <|
                \_ ->
                    run "doors.street.door_sound = { open = \"event:/sliding_open\", close = \"event:/sliding_close\" }\ndoors.street.verb_open(doors.street)\ndoors.street._state = \"open\"\ndoors.street.verb_close(doors.street)\nreturn nil"
                        |> Result.map (Tuple.second >> doorEffects >> List.filter (\e -> e.name == "sound_play") >> List.map .args)
                        |> Expect.equal
                            (Ok
                                [ [ Number 1, String "event:/sliding_open", Bool False, Nil ]
                                , [ Number 2, String "event:/sliding_close", Bool False, Nil ]
                                ]
                            )
            , test "the verb_ok checks follow the door's state" <|
                \_ ->
                    returns "let d = doors.street\nlet closed = String.format(\"%s %s %s\", [String.from(d.verb_ok_open(d)), String.from(d.verb_ok_close(d)), String.from(d.verb_ok_use(d))])\nd._state = \"open\"\nreturn String.format(\"%s / %s %s %s\", [closed, String.from(d.verb_ok_open(d)), String.from(d.verb_ok_close(d)), String.from(d.verb_ok_use(d))])"
                        |> Expect.equal (Ok (String "true false false / false true true"))
            , test "using a closed door does nothing" <|
                \_ ->
                    run "doors.street.verb_use(doors.street)\nreturn nil"
                        |> Result.map (Tuple.second >> doorEffects)
                        |> Expect.equal (Ok [])
            , test "using an open door arrives through its pair, already open, one step into the scene, and the pair defaults to open again" <|
                \_ ->
                    case run "doors.street._state = \"open\"\ndoors.street.verb_use(doors.street)\nreturn doors.diner.default_verb" of
                        Ok ( value, state ) ->
                            ( value, doorEffects state )
                                |> Expect.equal
                                    ( String "verb_open"
                                    , [ { name = "set_state", args = [ Number 3011, String "open", Bool True ] }
                                      , { name = "enter_scene", args = [ Number 1000, Number 3011 ] }
                                      , { name = "walk_forward", args = [ Number 1000, Number 4 ] }
                                      ]
                                    )

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a street exit arrives at the other exit with no state to open, and steps into the scene" <|
                \_ ->
                    run "let exits = {}\nexits.a = define_object(\"a_exit\", { name = \"A Street\", default_verb = \"verb_walk_to\", verb_walk_to = function(self):\n    exit_scene_from_door(self, exits.b)\n    return nil\nend })\nexits.b = define_object(\"b_exit\", { name = \"Main Street\" })\nexits.a._id = 3020\nexits.b._id = 3021\nexits.a.verb_walk_to(exits.a)\nreturn nil"
                        |> Result.map (Tuple.second >> doorEffects)
                        |> Expect.equal
                            (Ok
                                [ { name = "enter_scene", args = [ Number 1000, Number 3021 ] }
                                , { name = "walk_forward", args = [ Number 1000, Number 4 ] }
                                ]
                            )
            , test "hover: a street exit offers to walk there" <|
                \_ ->
                    returns "let exit = define_object(\"a_exit\", { name = \"A Street\", default_verb = \"verb_walk_to\", verb_walk_to = function(self): return nil end })\nreturn _create_hover_name(exit)"
                        |> Expect.equal (Ok (String "Walk to A Street"))
            , test "hover: a closed door offers to open it, an open one says where it leads" <|
                \_ ->
                    returns "let closed = _create_hover_name(doors.street)\ndoors.street.default_verb = \"verb_use\"\ndoors.street._state = \"open\"\nreturn String.format(\"%s / %s\", [closed, _create_hover_name(doors.street)])"
                        |> Expect.equal (Ok (String "Open door / Leave the Diner"))
            ]
        , describe "Actor.set_costume(actor, costume)" <|
            [ test "queues a set_costume effect naming the actor's id and the new costume name" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.set_costume(taylor, "DeloresDancingAnimation")
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            -- define_actor above also queues its own create_actor effect --
                            -- filtered out here, this test is only about set_costume's own effect.
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible") (hostEffects state)
                                |> Expect.equal [ { name = "set_costume", args = [ Number 1000, String "DeloresDancingAnimation" ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "wrong second argument type" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.set_costume(taylor, 1)"
                        |> Expect.equal (Err (TypeError { expected = "String", got = Number 1 }))
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_costume({ health = 100 }, \"DeloresDancingAnimation\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.set_costume(\"DeloresDancingAnimation\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Actor.lock_facing(actor, direction) / Actor.unlock_facing(actor) -- DeloresDev's actorLockFacing" <|
            [ test "lock_facing queues a lock_facing effect naming the actor's id and the direction" <|
                \_ ->
                    lockFacingEffects "Actor.lock_facing(taylor, \"Front\")"
                        |> Expect.equal (Ok [ { name = "lock_facing", args = [ Number 1000, String "Front" ] } ])
            , test "unlock_facing queues an unlock_facing effect naming the actor's id" <|
                \_ ->
                    lockFacingEffects "Actor.unlock_facing(taylor)"
                        |> Expect.equal (Ok [ { name = "unlock_facing", args = [ Number 1000 ] } ])
            , test "an unrecognized direction is a TypeError" <|
                \_ ->
                    case runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.lock_facing(taylor, \"Sideways\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an actor argument with no id field is a TypeError, for both" <|
                \_ ->
                    [ runWithState "return Actor.lock_facing({ health = 100 }, \"Front\")"
                    , runWithState "return Actor.unlock_facing({ health = 100 })"
                    ]
                        |> List.map
                            (\result ->
                                case result of
                                    Err (TypeError { expected }) ->
                                        expected

                                    _ ->
                                        "no TypeError"
                            )
                        |> Expect.equal [ "an actor table (with an id field)", "an actor table (with an id field)" ]
            , test "wrong argument counts" <|
                \_ ->
                    ( runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.lock_facing(taylor)"
                    , runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.unlock_facing(taylor, \"Front\")"
                    )
                        |> Expect.equal ( Err (WrongArgCount { expected = 2, got = 1 }), Err (WrongArgCount { expected = 1, got = 2 }) )
            ]
        , describe "Actor.face(actor, direction) -- folds actorTurnTo/actorFace into one instant facing change (design/Actor Functions.md)" <|
            [ test "queues a face effect naming the actor's id and the direction name" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.face(taylor, "Back")
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible") (hostEffects state)
                                |> Expect.equal [ { name = "face", args = [ Number 1000, String "Back" ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an unrecognized direction string is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.face(taylor, \"Sideways\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "one of \"Front\"/\"Right\"/\"Back\"/\"Left\"" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.face({ health = 100 }, \"Back\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.face(\"Back\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Actor.set_use_position(actor, target) -- DeloresDev's actorUsePos(actor, spot)" <|
            [ test "queues a use_position effect naming the actor's id and the target's (a spot, here a stand-in table with an _id)" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.set_use_position(taylor, { _id = 3200 })
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible") (hostEffects state)
                                |> Expect.equal [ { name = "use_position", args = [ Number 1000, Number 3200 ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a target with no id field is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.set_use_position(taylor, { x = 10, y = 20 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "a spot, an object or an actor (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_use_position({ health = 100 }, { _id = 3200 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count: the old position-and-direction form is gone" <|
                \_ ->
                    runWithState "return Actor.set_use_position({ _id = 1000 }, { x = 1, y = 2 }, \"Front\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 3 }))
            ]
        , describe "Actor.stop_walking(actor) -- mirrors silence's own \"remove a specific motor kind\" shape, against Walking instead of Talking" <|
            [ test "queues a stop_walking effect naming the actor's id" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.stop_walking(taylor)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible") (hostEffects state)
                                |> Expect.equal [ { name = "stop_walking", args = [ Number 1000 ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.stop_walking({ health = 100 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.stop_walking()"
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 0 }))
            ]
        , describe "Actor.walk_forward(actor, distance) -- carries only actor id + distance; live anchor/direction resolution happens at WorldChange-apply-time in Main.elm, not here (see the query-state gap this native deliberately sidesteps)" <|
            [ test "queues a walk_forward effect naming the actor's id and the distance" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.walk_forward(taylor, 50)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible") (hostEffects state)
                                |> Expect.equal [ { name = "walk_forward", args = [ Number 1000, Number 50 ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a non-number distance is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.walk_forward(taylor, "far")
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "Number" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.walk_forward({ health = 100 }, 50)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.walk_forward(50)"
                        |> Expect.equal (Err (WrongArgCount { expected = 2, got = 1 }))
            ]
        , describe "Actor.set_hotspot(actor, top_left, bottom_right) -- closes a real gap: only JSON-driven objects got a real clickable hotspot before this, a define_actor'd actor was stuck at Rect.zero forever" <|
            [ test "queues a set_hotspot effect naming the actor's id and the two corners -- on top of define_actor's own default one" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.set_hotspot(taylor, { x = -10, y = -5 }, { x = 10, y = 40 })
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name == "set_hotspot") (hostEffects state)
                                |> Expect.equal
                                    [ { name = "set_hotspot", args = [ Number 1000, Number -18, Number -25, Number 18, Number 45 ] }
                                    , { name = "set_hotspot", args = [ Number 1000, Number -10, Number -5, Number 10, Number 40 ] }
                                    ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a corner table missing x/y is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.set_hotspot(taylor, { nope = 1 }, { x = 18, y = 70 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table and two { x, y } corner tables" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.set_hotspot({ health = 100 }, { x = -18, y = 0 }, { x = 18, y = 70 })" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table and two { x, y } corner tables" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.set_hotspot({ x = -18, y = 0 }, { x = 18, y = 70 })"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 2 }))
            ]
        , describe "Actor.hide_layer(actor, layer, state=true) / Actor.show_layer(actor, layer, state=true) -- the same underlying \"set this layer's visibility\" primitive under two names, evidenced by IdleHelpers.dinky's actorEyesLook toggling eyes_left/eyes_right on the same call shape" <|
            [ test "hide_layer(actor, layer), 2-arg default, hides" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.hide_layer(taylor, "pirate_hat")
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name == "set_layer_visible") (hostEffects state)
                                |> List.reverse
                                |> List.head
                                |> Expect.equal (Just { name = "set_layer_visible", args = [ Number 1000, String "pirate_hat", Bool False ] })

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "show_layer(actor, layer), 2-arg default, shows" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.show_layer(taylor, "pirate_hat")
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name == "set_layer_visible") (hostEffects state)
                                |> List.reverse
                                |> List.head
                                |> Expect.equal (Just { name = "set_layer_visible", args = [ Number 1000, String "pirate_hat", Bool True ] })

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "hide_layer(actor, layer, true) hides -- same as omitting state" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.hide_layer(taylor, "pirate_hat", true)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name == "set_layer_visible") (hostEffects state)
                                |> List.reverse
                                |> List.head
                                |> Expect.equal (Just { name = "set_layer_visible", args = [ Number 1000, String "pirate_hat", Bool False ] })

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "hide_layer(actor, layer, false) inverts -- shows" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.hide_layer(taylor, "pirate_hat", false)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name == "set_layer_visible") (hostEffects state)
                                |> List.reverse
                                |> List.head
                                |> Expect.equal (Just { name = "set_layer_visible", args = [ Number 1000, String "pirate_hat", Bool True ] })

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "show_layer(actor, layer, false) inverts -- hides" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.show_layer(taylor, "pirate_hat", false)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            List.filter (\e -> e.name == "set_layer_visible") (hostEffects state)
                                |> List.reverse
                                |> List.head
                                |> Expect.equal (Just { name = "set_layer_visible", args = [ Number 1000, String "pirate_hat", Bool False ] })

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an actor argument with no id field is a TypeError, not a crash (hide_layer)" <|
                \_ ->
                    case runWithState "return Actor.hide_layer({ health = 100 }, \"pirate_hat\")" of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a non-Bool third argument is a TypeError (show_layer)" <|
                \_ ->
                    case runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.show_layer(taylor, \"pirate_hat\", 1)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "Bool" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a non-String second argument is a TypeError (hide_layer)" <|
                \_ ->
                    case runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.hide_layer(taylor, 1)" of
                        Err (TypeError { expected }) ->
                            Expect.equal "String" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count (show_layer)" <|
                \_ ->
                    runWithState "return Actor.show_layer(\"pirate_hat\")"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 1 }))
            ]
        , describe "Actor.setLayerVisible (backs hide_layer/show_layer)" <|
            [ test "visible = False adds the layer to hiddenLayers" <|
                \_ ->
                    Actor.make 1000 "Taylor"
                        |> Actor.setLayerVisible "pirate_hat" False
                        |> .hiddenLayers
                        |> Set.member "pirate_hat"
                        |> Expect.equal True
            , test "visible = True removes it again" <|
                \_ ->
                    Actor.make 1000 "Taylor"
                        |> Actor.setLayerVisible "pirate_hat" False
                        |> Actor.setLayerVisible "pirate_hat" True
                        |> .hiddenLayers
                        |> Set.member "pirate_hat"
                        |> Expect.equal False
            ]
        , describe "Actor.visibleLayers (pure -- which of a layered animation's own layers should draw, no SpriteSheet/WebGL involved)" <|
            [ test "a layer in hiddenLayers is excluded" <|
                \_ ->
                    let
                        actor =
                            Actor.make 1000 "Taylor" |> Actor.setLayerVisible "pirate_hat" False

                        layers =
                            [ testLayer "body", testLayer "pirate_hat" ]
                    in
                    Actor.visibleLayers (Time.millisToPosix 0) actor layers
                        |> List.map (\( _, layer ) -> layer.name)
                        |> Expect.equal [ "body" ]
            , test "every non-blink layer needs only the hiddenLayers check, no timing gate" <|
                \_ ->
                    let
                        actor =
                            Actor.make 1000 "Taylor"

                        layers =
                            [ testLayer "body", testLayer "head1" ]
                    in
                    Actor.visibleLayers (Time.millisToPosix 0) actor layers
                        |> List.map (\( _, layer ) -> layer.name)
                        |> Expect.equal [ "body", "head1" ]
            , test "blink is excluded even when not hidden, if its own timing gate says no (actor is walking)" <|
                \_ ->
                    let
                        actor =
                            Actor.make 1000 "Taylor" |> Actor.walkTo (vec2 0 0) [] (vec2 10 10) Nothing

                        layers =
                            [ testLayer "body", testLayer "blink" ]
                    in
                    Actor.visibleLayers (Time.millisToPosix 0) actor layers
                        |> List.map (\( _, layer ) -> layer.name)
                        |> Expect.equal [ "body" ]
            , test "blink is excluded while the actor shows anything but stand (a played gesture)" <|
                \_ ->
                    let
                        actor =
                            Actor.make 1000 "Taylor" |> Actor.setAnimation "kick" Settled

                        layers =
                            [ testLayer "body", testLayer "blink" ]
                    in
                    Actor.visibleLayers (Time.millisToPosix 0) actor layers
                        |> List.map (\( _, layer ) -> layer.name)
                        |> Expect.equal [ "body" ]
            , test "original list index is preserved through filtering, not the post-filter position" <|
                \_ ->
                    let
                        actor =
                            Actor.make 1000 "Taylor" |> Actor.setLayerVisible "head1" False

                        layers =
                            [ testLayer "body", testLayer "head1", testLayer "pirate_hat" ]
                    in
                    Actor.visibleLayers (Time.millisToPosix 0) actor layers
                        |> List.map Tuple.first
                        |> Expect.equal [ 0, 2 ]
            , describe "a talking actor's mouth (measured from DeloresDev: one of head1-head5 every 0.11 s, at random)" <|
                let
                    headLayers =
                        List.map (\n -> testLayer ("head" ++ String.fromInt n)) (List.range 1 6)

                    layers =
                        testLayer "body" :: headLayers

                    -- What DeloresDev's `hideDefaultLayers` leaves: head1 shown.
                    resting actor =
                        List.foldl (\n -> Actor.setLayerVisible ("head" ++ String.fromInt n) False) actor (List.range 2 6)

                    talking id =
                        Actor.make id "Taylor" |> resting |> Motor.say Color.white "Hello there, how are you?" []

                    shown millis actor layerList =
                        Actor.visibleLayers (Time.millisToPosix millis) actor layerList
                            |> List.map (\( _, layer ) -> layer.name)

                    -- The head shown in each of `count` consecutive 110 ms slots.
                    headsOver count actor layerList =
                        List.range 0 (count - 1)
                            |> List.map (\slot -> shown (slot * 110 + 55) actor layerList |> List.filter (String.startsWith "head"))
                in
                [ test "exactly one head draws, and the body still does" <|
                    \_ ->
                        shown 500 (talking 1000) layers
                            |> Expect.all
                                [ List.member "body" >> Expect.equal True
                                , List.filter (String.startsWith "head") >> List.length >> Expect.equal 1
                                ]
                , test "only head1 to head5, each about a fifth of the time" <|
                    \_ ->
                        let
                            picks =
                                headsOver 500 (talking 1000) layers |> List.concat

                            share name =
                                toFloat (List.length (List.filter ((==) name) picks)) / 500
                        in
                        ( List.length picks, List.map share [ "head1", "head2", "head3", "head4", "head5", "head6" ] |> List.map (\s -> s > 0.12 && s < 0.28) )
                            |> Expect.equal ( 500, [ True, True, True, True, True, False ] )
                , test "the same head all through a slot" <|
                    \_ ->
                        List.map (\millis -> shown millis (talking 1000) layers) [ 2210, 2260, 2309 ]
                            |> (\all -> List.map ((==) (shown 2210 (talking 1000) layers)) all)
                            |> Expect.equal [ True, True, True ]
                , test "picked again from slot to slot, repeats allowed" <|
                    \_ ->
                        let
                            heads =
                                headsOver 200 (talking 1000) layers

                            changes =
                                List.map2 (/=) heads (List.drop 1 heads) |> List.filter identity |> List.length
                        in
                        -- An even pick out of five changes 80% of the time.
                        Expect.all [ Expect.greaterThan 140, Expect.lessThan 180 ] changes
                , test "two actors talking at once move their mouths differently" <|
                    \_ ->
                        headsOver 50 (talking 1000) layers |> Expect.notEqual (headsOver 50 (talking 1001) layers)
                , test "a head the animation lacks shows as head1" <|
                    \_ ->
                        let
                            fewer =
                                [ testLayer "body", testLayer "head1", testLayer "head2" ]

                            picks =
                                headsOver 200 (talking 1000) fewer |> List.concat
                        in
                        ( List.all (\name -> name == "head1" || name == "head2") picks
                        , List.length (List.filter ((==) "head1") picks) > 120
                        )
                            |> Expect.equal ( True, True )
                , test "a silent actor shows the scripts' heads: head1" <|
                    \_ ->
                        shown 500 (Actor.make 1000 "Taylor" |> resting) layers
                            |> Expect.equal [ "body", "head1" ]
                , test "when the scripts hid head1 (another head set), the heads keep following hiddenLayers" <|
                    \_ ->
                        let
                            otherSet =
                                talking 1000 |> Actor.setLayerVisible "head1" False
                        in
                        shown 500 otherSet (layers ++ [ testLayer "head_nm1" ])
                            |> Expect.equal [ "body", "head_nm1" ]
                ]
            ]
        , describe "Actor.renderScale (the scene's scale curve applies by kind, not by the animation's shape)"
            [ test "a character follows the scene's scale" <|
                \_ ->
                    Actor.renderScale 0.6 (Actor.make 1000 "Taylor")
                        |> Expect.within (Expect.Absolute 0.0001) 0.6
            , test "a scene object always draws at 1" <|
                \_ ->
                    Actor.renderScale 0.6 (Actor.make 3000 "radio")
                        |> Expect.within (Expect.Absolute 0.0001) 1
            ]
        , describe "Actor.place_at(actor, scene, target) -- DeloresDev's actorAt(actor, room, pos|object|actor)" <|
            [ test "a position queues place_at_position, naming the actor's id, the scene's id, and the position" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            let diner = define_scene("Diner", {})
                            Actor.place_at(taylor, diner, { x = 10, y = 20 })
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            -- define_actor above also queues its own create_actor effect, and
                            -- define_scene a set_interactive for each object it adds --
                            -- filtered out here, this test is only about place_at's own effect.
                            List.filter (\e -> e.name /= "create_actor" && e.name /= "set_hotspot" && e.name /= "set_layer_visible" && e.name /= "set_interactive") (hostEffects state)
                                |> Expect.equal [ { name = "place_at_position", args = [ Number 1000, Number 3, Number 10, Number 20 ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let diner = define_scene("Diner", {})
                            return Actor.place_at({ health = 100 }, diner, { x = 10, y = 20 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a scene argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.place_at(taylor, { name = "nope" }, { x = 10, y = 20 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "a scene table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a position table missing x/y is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            let diner = define_scene("Diner", {})
                            return Actor.place_at(taylor, diner, { nope = 1 })
                            """
                    of
                        Err (TypeError { expected }) ->
                            Expect.equal "a { x, y } position, or an object, spot or actor table" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "a spot of that scene queues place_at_object, naming the actor, the scene and the spot" <|
                \_ ->
                    placeAtEffects "let diner = define_scene(\"Diner\", {})\nActor.place_at(taylor, diner, diner.daveSpot1)"
                        |> Expect.equal (Ok [ { name = "place_at_object", args = [ Number 1000, Number 3, Number 3002 ] } ])
            , test "another actor queues place_at_object too" <|
                \_ ->
                    placeAtEffects "let diner = define_scene(\"Diner\", {})\nlet bob = define_actor(\"Bob\", {})\nActor.place_at(taylor, diner, bob)"
                        |> Expect.equal (Ok [ { name = "place_at_object", args = [ Number 1000, Number 3, Number 1001 ] } ])
            , test "a spot of another scene is a TypeError" <|
                \_ ->
                    placeAtEffects "let diner = define_scene(\"Diner\", {})\nActor.place_at(taylor, diner, { _id = 3002, _scene_id = 99 })"
                        |> isTypeError "an object or spot of that same scene"
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.place_at(1, 2)"
                        |> Expect.equal (Err (WrongArgCount { expected = 3, got = 2 }))
            ]
        , test "multiple calls accumulate in call order, not reversed" <|
            \_ ->
                case
                    runWithState
                        """
                        let taylor = define_actor("Taylor", { health = 100 })
                        Actor.say_line(taylor, "first")
                        Actor.walk_to(taylor, { x = 1, y = 2 })
                        Actor.shut_up()
                        return nil
                        """
                of
                    Ok ( _, state ) ->
                        -- define_actor's own create_actor/hide_default_layers
                        -- (11 set_layer_visible calls)/set_hotspot effects land
                        -- first, matching real push order -- still proves
                        -- accumulation isn't reversed.
                        List.map .name (hostEffects state)
                            |> Expect.equal
                                ("create_actor"
                                    :: List.repeat 11 "set_layer_visible"
                                    ++ [ "set_hotspot", "say_line", "walk_to_position", "shut_up" ]
                                )

                    Err err ->
                        Expect.fail ("expected success, got: " ++ Debug.toString err)
        , test "the Actor namespace is not part of the language's own stdlib -- absent unless a caller wires Engine.Actor.natives in, unlike Math/String/print/type" <|
            \_ ->
                (Zak.init () [] |> Zak.run "return Actor.say_line(nil, \"Hi\")" |> Result.map Tuple.first)
                    |> Result.mapError Zak.errorProblem
                    |> Expect.equal (Err (UndefinedName "Actor"))
        , describe "the current animation (Actor.animation): one, unless the actor shows nothing" <|
            let
                flat name loop =
                    Animation name Nothing Nothing loop (Frames []) Nothing []

                currentName actor =
                    Maybe.map .name actor.animation
            in
            [ test "a character starts on a looping stand" <|
                \_ ->
                    (Actor.make 1000 "Taylor").animation
                        |> Expect.equal (Just { name = "stand", playback = Playing { startTime = Time.millisToPosix 0, loop = True } })
            , test "starting a walk plays walk, arriving plays stand again" <|
                \_ ->
                    let
                        walking =
                            Actor.make 1000 "Taylor" |> Actor.walkTo (vec2 0 0) [] (vec2 10 0) Nothing

                        ( _, arrived ) =
                            walking |> Motor.update 1.0 |> Tuple.second |> Motor.update 1.0
                    in
                    ( currentName walking, currentName arrived )
                        |> Expect.equal ( Just "walk", Just "stand" )
            , test "stop_walking mid-walk goes back to stand" <|
                \_ ->
                    Actor.make 1000 "Taylor"
                        |> Actor.walkTo (vec2 0 0) [] (vec2 10 0) Nothing
                        |> Motor.stopWalking
                        |> currentName
                        |> Expect.equal (Just "stand")
            , test "stop_walking when not walking leaves a played animation alone" <|
                \_ ->
                    Actor.make 1000 "Taylor"
                        |> Actor.setAnimation "kick" Settled
                        |> Motor.stopWalking
                        |> currentName
                        |> Expect.equal (Just "kick")
            , test "setState records the label and plays the animation of the same name" <|
                \_ ->
                    let
                        door =
                            Actor.make 3002 "door"
                                |> (\a -> { a | animation = Animation.resting "closed" [ flat "closed" False, flat "open" False ] })
                    in
                    Actor.setState "open" Settled door
                        |> (\a -> ( a.state, a.animation ))
                        |> Expect.equal ( Just "open", Just { name = "open", playback = Settled } )
            , describe "stateWarning (a state the object's art has no animation for)"
                (let
                    poster =
                        { name = "poster"
                        , kind = Scene.Default
                        , position = vec2 0 0
                        , usePosition = Nothing
                        , hotspot = Nothing
                        , useDirection = Nothing
                        , zOrder = Nothing
                        , animations = [ flat "on" False, flat "off" False ]
                        , layer = Nothing
                        , usepos2 = Nothing
                        , usedir2 = Nothing
                        }

                    alleyway =
                        Scene.make "Alleyway"

                    scenes =
                        Zipper.singleton { alleyway | id = 2, objects = [ poster, { poster | name = "exit", animations = [] } ] }

                    inAlleyway name =
                        Actor.make 3000 name |> (\a -> { a | sceneId = Just 2 })
                 in
                 [ test "a state its art has: no warning" <|
                    \_ -> Actor.stateWarning scenes "on" (inAlleyway "poster") |> Expect.equal Nothing
                 , test "a state its art lacks: a warning naming the art it has" <|
                    \_ ->
                        Actor.stateWarning scenes "lit" (inAlleyway "poster")
                            |> Expect.equal (Just "poster has no \"lit\" animation, so it shows nothing (its art has: on, off)")
                 , test "an object with no art at all: its state is plain data, no warning" <|
                    \_ -> Actor.stateWarning scenes "open" (inAlleyway "exit") |> Expect.equal Nothing
                 , test "a character (not one of the scene's objects): no warning" <|
                    \_ -> Actor.stateWarning scenes "lit" (inAlleyway "Delores") |> Expect.equal Nothing
                 ]
                )
            , test "setState to gone makes the object non-interactive, and another state doesn't undo it" <|
                \_ ->
                    let
                        bottle =
                            Actor.make 3003 "bottle" |> Actor.setState "gone" Settled
                    in
                    ( bottle.interactive, (Actor.setState "here" Settled bottle).interactive )
                        |> Expect.equal ( False, False )
            , test "any other state leaves interactive alone" <|
                \_ ->
                    (Actor.make 3002 "door" |> Actor.setState "open" Settled).interactive
                        |> Expect.equal True
            , test "setState on an object showing nothing (no default art) shows that state" <|
                \_ ->
                    Actor.make 3004 "poster"
                        |> (\a -> { a | animation = Nothing })
                        |> Actor.setState "on" Settled
                        |> (\a -> ( a.state, a.animation ))
                        |> Expect.equal ( Just "on", Just { name = "on", playback = Settled } )
            ]
        , describe "Actor.settleIfFinished / Actor.isAnimating (TWP's Anim::disable and isAnimating)" <|
            let
                at ms =
                    Time.millisToPosix ms

                -- 3 frames at the 10 fps default: 300 ms to play through.
                flare loop =
                    Animation "flare" Nothing Nothing loop (Frames [ "a", "b", "c" ]) Nothing []

                layer fps frameCount =
                    Layer "layer" Nothing fps (List.repeat frameCount "f") [] []

                -- One frame at 10 fps (100 ms) and three at 4 fps (750 ms).
                layered =
                    Animation "layered" Nothing Nothing False (Layers [ layer Nothing 1, layer (Just 4) 3 ]) Nothing []

                gone =
                    Animation "gone" Nothing Nothing False (Frames []) Nothing []

                showing name loop =
                    Actor.make 3005 "fireball"
                        |> Actor.setAnimation name (Playing { startTime = at 1000, loop = loop })

                playback actor =
                    Maybe.map .playback actor.animation
            in
            [ test "a non-looping animation keeps playing until played through, then settles" <|
                \_ ->
                    ( showing "flare" False |> Actor.settleIfFinished (at 1299) [ flare False ] |> playback
                    , showing "flare" False |> Actor.settleIfFinished (at 1300) [ flare False ] |> playback
                    )
                        |> Expect.equal ( Just (Playing { startTime = at 1000, loop = False }), Just Settled )
            , test "a looping one never settles, asked to loop or authored to" <|
                \_ ->
                    ( showing "flare" True |> Actor.settleIfFinished (at 9000) [ flare False ] |> playback
                    , showing "flare" False |> Actor.settleIfFinished (at 9000) [ flare True ] |> playback
                    )
                        |> Expect.equal ( Just (Playing { startTime = at 1000, loop = True }), Just (Playing { startTime = at 1000, loop = False }) )
            , test "a layered one settles once its slowest layer is done" <|
                \_ ->
                    ( showing "layered" False |> Actor.settleIfFinished (at 1500) [ layered ] |> playback
                    , showing "layered" False |> Actor.settleIfFinished (at 1750) [ layered ] |> playback
                    )
                        |> Expect.equal ( Just (Playing { startTime = at 1000, loop = False }), Just Settled )
            , test "one with no frames, or a name the actor doesn't have, settles at once" <|
                \_ ->
                    ( showing "gone" False |> Actor.settleIfFinished (at 1000) [ gone ] |> playback
                    , showing "missing" False |> Actor.settleIfFinished (at 1000) [ flare False ] |> playback
                    )
                        |> Expect.equal ( Just Settled, Just Settled )
            , test "the name resolves with the facing suffix, as when drawing" <|
                \_ ->
                    Actor.make 1000 "Dave"
                        |> Actor.setDirection Front
                        |> Actor.setAnimation "cooking" (Playing { startTime = at 1000, loop = False })
                        |> Actor.settleIfFinished (at 1200) [ { gone | name = "cooking_front", content = Frames [ "a", "b", "c" ] } ]
                        |> playback
                        |> Expect.equal (Just (Playing { startTime = at 1000, loop = False }))
            , describe "triggersReached (which frames an animation that just replaced another fires)" <|
                let
                    -- `step` on the second of two frames, 100 ms each.
                    walk =
                        { gone | name = "walk_front", content = Frames [ "a", "b" ], triggers = [ Nothing, Just "step" ] }

                    walking =
                        Actor.make 1000 "Dave"
                            |> Actor.setDirection Front
                            |> Actor.setAnimation "walk" Animation.looping
                in
                [ test "the same animation as before fires the frame it moved on to" <|
                    \_ ->
                        walking
                            |> Actor.triggersReached (at 1050) (at 1110) walking.animation [ walk ]
                            |> Expect.equal [ "step" ]
                , test "a shared-clock loop that just came in fires nothing on the frame it shows first" <|
                    \_ ->
                        walking
                            |> Actor.triggersReached (at 1050) (at 1110) (Just { name = "stand", playback = Animation.looping }) [ walk ]
                            |> Expect.equal []
                , test "an animation played since before counts from its own start" <|
                    \_ ->
                        Actor.make 1000 "Dave"
                            |> Actor.setDirection Front
                            |> Actor.setAnimation "walk" (Playing { startTime = at 1000, loop = False })
                            |> Actor.triggersReached (at 1000) (at 1110) (Just { name = "stand", playback = Animation.looping }) [ walk ]
                            |> Expect.equal [ "step" ]
                ]
            , test "isAnimating: playing is animating, settled isn't, nor stand, nor nothing" <|
                \_ ->
                    [ showing "flare" False
                    , showing "walk" True
                    , showing "flare" False |> Actor.setAnimation "flare" Settled
                    , showing "stand" True
                    , showing "flare" False |> (\a -> { a | animation = Nothing })
                    ]
                        |> List.map Actor.isAnimating
                        |> Expect.equal [ True, True, False, False, False ]
            , test "Actor.is_animating is true at once after set_state and play_animation, false after an instant state or stand" <|
                \_ ->
                    runWithState
                        """
                        let fireball = define_object("fireball", {})
                        fireball._id = 3002
                        fireball._is_animating = false
                        let seen = {}
                        Actor.set_state(fireball, "flare_up_down")
                        seen.a = Actor.is_animating(fireball)
                        Actor.set_state(fireball, "gone", true)
                        seen.b = Actor.is_animating(fireball)
                        Actor.play_animation(fireball, "flare_loop", true)
                        seen.c = Actor.is_animating(fireball)
                        Actor.play_animation(fireball, "stand")
                        seen.d = Actor.is_animating(fireball)
                        return String.format("%s %s %s %s", [String.from(seen.a), String.from(seen.b), String.from(seen.c), String.from(seen.d)])
                        """
                        |> Result.map Tuple.first
                        |> Expect.equal (Ok (String "true false true false"))
            ]
        , describe "actorZOrder / objectZOrder (moved here from Engine.Scene -- only ever consumed here and in Main.elm; see Main.elm's own AnimationFrame refresh -- confirmed against real engines/twp source, 'actors typically have a sort order of their Y position')" <|
            [ test "actorZOrder reuses objectZOrder's own formula/offset, not a separate scheme" <|
                \_ ->
                    Actor.actorZOrder 180 100 |> Expect.equal (Actor.objectZOrder (180 - 100))
            , test "an actor at the very back of a scene keys under every real object zOrder for that scene's own height (holds up to sceneHeight; real zOrder never exceeds it in practice -- Diner's own real range is 44-168, well under its 180 height)" <|
                \_ ->
                    let
                        key =
                            Actor.actorZOrder 180 0
                    in
                    List.range 1 179
                        |> List.map Actor.objectZOrder
                        |> List.all (\objectKey -> key < objectKey)
                        |> Expect.equal True
            , test "an actor at the very front of any scene (y = sceneHeight) keys at or above every real object" <|
                \_ ->
                    let
                        key =
                            Actor.actorZOrder 180 180
                    in
                    List.range 1 200
                        |> List.map Actor.objectZOrder
                        |> List.all (\objectKey -> key >= objectKey)
                        |> Expect.equal True
            , test "Diner's own real numbers: an actor at Dave's authored spot (y = 104) draws behind kitchen (zOrder 74)" <|
                \_ ->
                    Actor.actorZOrder 180 104 |> Expect.lessThan (Actor.objectZOrder 74)
            , test "Diner's own real numbers: an actor further into the scene (y = 150) draws in front of kitchen (zOrder 74)" <|
                \_ ->
                    Actor.actorZOrder 180 150 |> Expect.greaterThan (Actor.objectZOrder 74)
            ]
        , describe "_create_hover_name(object) (Game/SystemHelpers.zak, ported from SystemHelpers.dinky -- the hover text / cursor sentence)" <|
            let
                hover body =
                    runWithState body |> Result.map Tuple.first
            in
            [ test "label + name, default_verb unset -> falls back to verb_look_at" <|
                \_ ->
                    hover """
                        let hotDog = { name = "hot dog", verb_look_at = function(self): return nil end }
                        return _create_hover_name(hotDog)
                        """
                        |> Expect.equal (Ok (String "Look at hot dog"))
            , test "an explicit default_verb picks its own label" <|
                \_ ->
                    hover """
                        let radio = { name = "radio", default_verb = "verb_use", verb_use = function(self): return nil end }
                        return _create_hover_name(radio)
                        """
                        |> Expect.equal (Ok (String "Use radio"))
            , test "<verb>_desc replaces the whole sentence" <|
                \_ ->
                    hover """
                        let door = { name = "door", default_verb = "verb_use", verb_use_desc = "Enter Diner", verb_use = function(self): return nil end }
                        return _create_hover_name(door)
                        """
                        |> Expect.equal (Ok (String "Enter Diner"))
            , test "no name -> nil (nothing shown)" <|
                \_ ->
                    hover """
                        let thing = { verb_look_at = function(self): return nil end }
                        return _create_hover_name(thing)
                        """
                        |> Expect.equal (Ok Nil)
            , test "a default verb the object doesn't have -> nil" <|
                \_ ->
                    hover """
                        let dave = { name = "Dave", default_verb = "verb_talk_to" }
                        return _create_hover_name(dave)
                        """
                        |> Expect.equal (Ok Nil)
            , test "verb_ok_<verb> saying no -> nil" <|
                \_ ->
                    hover """
                        let radio = { name = "radio", default_verb = "verb_use",
                            verb_use = function(self): return nil end,
                            verb_ok_use = function(self, noun2): return false end }
                        return _create_hover_name(radio)
                        """
                        |> Expect.equal (Ok Nil)
            , test "name can be a function of its object (real getValue)" <|
                \_ ->
                    hover """
                        let glass = { filled = true, verb_look_at = function(self): return nil end,
                            name = function(self):
                                if self.filled:
                                    return "glass of water"
                                end
                                return "empty glass"
                            end }
                        return _create_hover_name(glass)
                        """
                        |> Expect.equal (Ok (String "Look at glass of water"))
            , test "an object whose only verb is verb_walk_to hovers with it (registerVerbs' chain)" <|
                \_ ->
                    hover """
                        let exit = { name = "Main Street", verb_walk_to = function(self): return nil end }
                        return _create_hover_name(exit)
                        """
                        |> Expect.equal (Ok (String "Walk to Main Street"))
            , test "a verb with no label (verb_instant's empty one) -> just the name, no leading space" <|
                \_ ->
                    hover """
                        let sign = { name = "sign", default_verb = "verb_instant", verb_instant = function(self): return nil end }
                        return _create_hover_name(sign)
                        """
                        |> Expect.equal (Ok (String "sign"))
            ]
        , describe "_default_verb(object) (Game/SystemHelpers.zak -- registerVerbs' fallback chain, then _clickedDownAt's checks)" <|
            let
                defaultVerb fields =
                    runWithState ("return _default_verb(" ++ fields ++ ")") |> Result.map Tuple.first

                verb name =
                    name ++ " = function(self): return nil end"
            in
            [ test "an explicit default_verb wins over the chain" <|
                \_ ->
                    defaultVerb ("{ default_verb = \"verb_use\", " ++ verb "verb_use" ++ ", " ++ verb "verb_look_at" ++ " }")
                        |> Expect.equal (Ok (String "verb_use"))
            , test "no default_verb: verb_look_at comes before verb_walk_to" <|
                \_ ->
                    defaultVerb ("{ " ++ verb "verb_walk_to" ++ ", " ++ verb "verb_look_at" ++ " }")
                        |> Expect.equal (Ok (String "verb_look_at"))
            , test "no default_verb: verb_examine, verb_read, verb_look_at_far and verb_instant are each picked on their own" <|
                \_ ->
                    [ "verb_examine", "verb_read", "verb_look_at_far", "verb_instant" ]
                        |> List.map (\name -> defaultVerb ("{ " ++ verb name ++ " }"))
                        |> Expect.equal [ Ok (String "verb_examine"), Ok (String "verb_read"), Ok (String "verb_look_at_far"), Ok (String "verb_instant") ]
            , test "no default_verb: verb_walk_to alone is picked" <|
                \_ ->
                    defaultVerb ("{ " ++ verb "verb_walk_to" ++ " }")
                        |> Expect.equal (Ok (String "verb_walk_to"))
            , test "a verb outside the chain is never picked without default_verb" <|
                \_ ->
                    defaultVerb ("{ " ++ verb "verb_use" ++ " }")
                        |> Expect.equal (Ok Nil)
            , test "no verbs at all -> nil" <|
                \_ ->
                    defaultVerb "{ name = \"thing\" }"
                        |> Expect.equal (Ok Nil)
            , test "an explicit default_verb the object doesn't have -> nil" <|
                \_ ->
                    defaultVerb "{ default_verb = \"verb_talk_to\" }"
                        |> Expect.equal (Ok Nil)
            , test "verb_ok_<verb> saying no -> nil" <|
                \_ ->
                    defaultVerb ("{ " ++ verb "verb_look_at" ++ ", verb_ok_look_at = function(self, noun2): return false end }")
                        |> Expect.equal (Ok Nil)
            ]
        , describe "_verbs_for(object) (Game/SystemHelpers.zak -- the verb pop-up's rows, real openVerbsFor)" <|
            let
                -- Each row as "verb=label", joined with "|", so a whole
                -- menu compares as one string.
                rows fields =
                    runWithState
                        ("let text = \"\"\nfor row in _verbs_for("
                            ++ fields
                            ++ "):\n    text = String.format(\"%s|%s=%s\", [text, row.verb, row.label])\nend\nreturn text"
                        )
                        |> Result.map Tuple.first

                verb name =
                    name ++ " = function(self): return nil end"
            in
            [ test "rows follow master_verb_list order, not the table's" <|
                \_ ->
                    rows ("{ " ++ verb "verb_pick_up" ++ ", " ++ verb "verb_look_at" ++ ", " ++ verb "verb_walk_to" ++ " }")
                        |> Expect.equal (Ok (String "|verb_walk_to=Walk to|verb_look_at=Look at|verb_pick_up=Pick up"))
            , test "a verb_ok_<verb> saying no leaves that verb out" <|
                \_ ->
                    rows ("{ " ++ verb "verb_open" ++ ", " ++ verb "verb_close" ++ ", verb_ok_open = function(self, noun2): return false end }")
                        |> Expect.equal (Ok (String "|verb_close=Close"))
            , test "two-noun verbs (verb_use_with_list) are never listed" <|
                \_ ->
                    rows ("{ " ++ verb "verb_give_to" ++ ", " ++ verb "verb_look_at" ++ " }")
                        |> Expect.equal (Ok (String "|verb_look_at=Look at"))
            , test "<verb>_text replaces the label, and may be a function" <|
                \_ ->
                    rows ("{ " ++ verb "verb_use" ++ ", verb_use_text = \"Enter\", " ++ verb "verb_open" ++ ", verb_open_text = function(self): return \"Pry\" end }")
                        |> Expect.equal (Ok (String "|verb_use=Enter|verb_open=Pry"))
            , test "fields that aren't functions, and _desc/_text fields, aren't verbs" <|
                \_ ->
                    rows "{ name = \"thing\", verb_look_at = \"not a function\", verb_use_desc = \"Enter Diner\" }"
                        |> Expect.equal (Ok (String ""))
            ]
        , describe "Inventory (Game/InventoryHelpers.zak, ported from InventoryHelpers.dinky -- items are plain Zak tables, owned per actor)" <|
            let
                run body =
                    runWithState body |> Result.map Tuple.first

                setup =
                    """
                    let hero = define_actor("Hero", {})
                    let sidekick = define_actor("Sidekick", {})
                    let key = define_inventory("key", { icon = "jail_key", name = "key" })
                    """
            in
            [ test "pickup_object adds the item to that actor's inventory" <|
                \_ ->
                    run (setup ++ "pickup_object(key, hero)\nreturn Array.length(get_inventory(hero))")
                        |> Expect.equal (Ok (Number 1))
            , test "picking up plays the pickup sound, unless silent" <|
                \_ ->
                    runWithState (setup ++ "pickup_object(key, hero)\npickup_object(key, sidekick, true)\nreturn nil")
                        |> Result.map (Tuple.second >> hostEffects >> List.filter (\e -> e.name == "sound_play") >> List.map .args)
                        |> Expect.equal (Ok [ [ Number 1, String "event:/objects/misc/pickup", Bool False, Nil ] ])
            , test "picking up the same item twice keeps one (the real pickupObject would duplicate it)" <|
                \_ ->
                    run (setup ++ "pickup_object(key, hero)\npickup_object(key, hero)\nreturn Array.length(get_inventory(hero))")
                        |> Expect.equal (Ok (Number 1))
            , test "inventories are per actor" <|
                \_ ->
                    run (setup ++ "pickup_object(key, hero)\nreturn String.format(\"%s %s\", [String.from(in_inventory(key, hero)), String.from(in_inventory(key, sidekick))])")
                        |> Expect.equal (Ok (String "true false"))
            , test "in_inventory defaults to the current actor" <|
                \_ ->
                    run (setup ++ "Actor.select(hero)\npickup_object(key)\nreturn in_inventory(key)")
                        |> Expect.equal (Ok (Bool True))
            , test "remove_inventory takes it out again" <|
                \_ ->
                    run (setup ++ "pickup_object(key, hero)\nremove_inventory(key, hero)\nreturn String.format(\"%d %s\", [Array.length(get_inventory(hero)), String.from(in_inventory(key, hero))])")
                        |> Expect.equal (Ok (String "0 false"))
            , test "define_inventory without an icon is an error" <|
                \_ ->
                    case run "return define_inventory(\"thing\", { name = \"thing\" })" of
                        Err (Problem _) ->
                            Expect.pass

                        other ->
                            Expect.fail ("expected a failed assertion, got: " ++ Debug.toString other)
            , test "Inventory.view lists the actor's items with resolved icons -- a string, or a function of the item (real get_icon)" <|
                \_ ->
                    run
                        (setup
                            ++ """
                            let glass = define_inventory("glass", { name = "glass", filled = true,
                                icon = function(self):
                                    if self.filled:
                                        return "glass_with_water"
                                    end
                                    return "glass"
                                end })
                            pickup_object(key, hero)
                            pickup_object(glass, hero)
                            let view = Inventory.view(hero)
                            return String.format("%s %s", [view[0].icon, view[1].icon])
                            """
                        )
                        |> Expect.equal (Ok (String "jail_key glass_with_water"))
            , test "a sentence about an inventory item runs its verb right away, without walking" <|
                \_ ->
                    case
                        runWithState
                            (setup
                                ++ """
                                let camera = define_inventory("camera", { icon = "polaroid_camera", name = "camera", default_verb = "verb_check",
                                    verb_check = function(self):
                                        Actor.say_line(Actor.current(), "Ten shots left.")
                                        return nil
                                    end })
                                Actor.select(hero)
                                pickup_object(camera)
                                _on_object_clicked(camera)
                                return nil
                                """
                            )
                    of
                        Ok ( _, state ) ->
                            (hostEffects state)
                                |> List.map .name
                                |> List.filter (\name -> name == "say_line" || name == "walk_to_position")
                                |> Expect.equal [ "say_line" ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            ]
        , describe "Actor.findAt (the frontmost interactive actor under the cursor, like engines/twp's objsAt/GetByZOrder)"
            [ test "Diner: hotDog1 (zsort 61) is in front of fireballsObject (zsort 96)" <|
                \_ ->
                    Actor.findAt Nothing (vec2 299 75.5) [ dinerHotDog1, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "hotDog1")
            , test "Diner: hotDog1 (zsort 61) is in front of hotDog2 (zsort 62)" <|
                \_ ->
                    Actor.findAt Nothing (vec2 303.5 79.5) [ dinerHotDog1, dinerHotDog2 ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "hotDog1")
            , test "Bank: bankKey (zsort 82) is in front of bankKeyHolder (zsort 85)" <|
                \_ ->
                    Actor.findAt Nothing
                        (vec2 486 62.5)
                        [ sceneObject 13 "bankKey" ( 486, 68 ) { x = -4, y = -7, width = 8, height = 12 } 82
                        , sceneObject 18 "bankKeyHolder" ( 504, 95 ) { x = -28, y = -38, width = 22, height = 7 } 85
                        ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "bankKey")
            , test "MainStreet: wrench (zsort 83) is in front of toolbag (zsort 84)" <|
                \_ ->
                    Actor.findAt Nothing
                        (vec2 1304.5 142.5)
                        [ sceneObject 41 "wrench" ( 1308, 143 ) { x = -9, y = -6, width = 17, height = 11 } 83
                        , sceneObject 42 "toolbag" ( 1298, 148 ) { x = -14, y = -11, width = 26, height = 20 } 84
                        ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "wrench")
            , test "Alleyway: box (zsort 74) is in front of boxStack (zsort 79), listed after it" <|
                \_ ->
                    Actor.findAt Nothing
                        (vec2 93.5 78.5)
                        [ sceneObject 5 "boxStack" ( 107, 65 ) { x = -20, y = -14, width = 31, height = 31 } 79
                        , sceneObject 6 "box" ( 96, 86 ) { x = -14, y = -11, width = 18, height = 18 } 74
                        ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "box")
            , test "a character in front of an object wins over it" <|
                \_ ->
                    Actor.findAt Nothing (vec2 299 75.5) [ dinerCharacter 150, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "dave")
            , test "a character behind an object loses to it" <|
                \_ ->
                    Actor.findAt Nothing (vec2 299 75.5) [ dinerCharacter 40, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "fireballsObject")
            , test "the current actor is never picked; the object behind them is" <|
                \_ ->
                    Actor.findAt (Just (dinerCharacter 150).id) (vec2 299 75.5) [ dinerCharacter 150, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "fireballsObject")
            , test "a non-interactive actor is skipped" <|
                \_ ->
                    Actor.findAt Nothing (vec2 299 75.5) [ Actor.setInteractive False dinerHotDog1, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "fireballsObject")
            , test "an actor that isn't visible is skipped" <|
                \_ ->
                    Actor.findAt Nothing (vec2 299 75.5) [ Actor.setVisible False dinerHotDog1, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "fireballsObject")
            , test "made visible again, it can be touched again: interactive was left alone" <|
                \_ ->
                    Actor.findAt Nothing (vec2 299 75.5) [ dinerHotDog1 |> Actor.setVisible False |> Actor.setVisible True, dinerFireballs ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "hotDog1")
            , test "on an equal zOrder, the higher id (later in the scene JSON) wins" <|
                \_ ->
                    Actor.findAt Nothing
                        (vec2 0 0)
                        [ sceneObject 1 "later" ( 0, 0 ) { x = -5, y = -5, width = 10, height = 10 } 50
                        , sceneObject 0 "earlier" ( 0, 0 ) { x = -5, y = -5, width = 10, height = 10 } 50
                        ]
                        |> Maybe.map .name
                        |> Expect.equal (Just "later")
            , test "nothing under the point gives Nothing" <|
                \_ ->
                    Actor.findAt Nothing (vec2 0 0) [ dinerHotDog1, dinerFireballs ]
                        |> Expect.equal Nothing
            ]
        ]


{-| A promoted scene object as `Engine.Actor.objectActor` builds it:
`index` is its place in the scene JSON's `objects` (its id is
`Engine.firstObjectId + index`), `zsort` its authored `zOrder`. Values in
the `findAt` tests are copied from `Game/Scenes/*.json`.
-}
sceneObject : Int -> String -> ( Float, Float ) -> Rect -> Int -> Actor
sceneObject index name ( x, y ) hotspot zsort =
    Actor.make (Engine.firstObjectId + index) name
        |> Actor.setPosition (vec2 x y)
        |> Actor.setHotspot hotspot
        |> (\actor -> { actor | zOrder = Actor.objectZOrder zsort })


dinerHotDog1 : Actor
dinerHotDog1 =
    sceneObject 2 "hotDog1" ( 299, 76 ) { x = -5, y = -4, width = 10, height = 15 } 61


dinerHotDog2 : Actor
dinerHotDog2 =
    sceneObject 3 "hotDog2" ( 308, 76 ) { x = -5, y = -4, width = 10, height = 16 } 62


dinerFireballs : Actor
dinerFireballs =
    sceneObject 47 "fireballsObject" ( 240, 90 ) { x = -1, y = -37, width = 65, height = 26 } 96


{-| A character in the Diner (180 px high) whose feet are at `feetY`, with
a hotspot covering the fireballs point, keyed the way `Main` keys a
costumed actor every frame (`Actor.actorZOrder`).
-}
dinerCharacter : Float -> Actor
dinerCharacter feetY =
    Actor.make Engine.firstCharacterId "dave"
        |> Actor.setPosition (vec2 299 75.5)
        |> Actor.setHotspot { x = -10, y = -10, width = 20, height = 20 }
        |> (\actor -> { actor | zOrder = Actor.actorZOrder 180 feetY })


{-| The `place_at_*` effects a script queues, after `let taylor =
define_actor("Taylor", {})`.
-}
placeAtEffects : String -> Result Problem (List HostEffect)
placeAtEffects source =
    runWithState ("let taylor = define_actor(\"Taylor\", {})\n" ++ source ++ "\nreturn nil")
        |> Result.map (Tuple.second >> hostEffects >> List.filter (\e -> String.startsWith "place_at" e.name))


isTypeError : String -> Result Problem a -> Expect.Expectation
isTypeError expected result =
    case result of
        Err (TypeError error) ->
            Expect.equal expected error.expected

        _ ->
            Expect.fail "expected a TypeError"


{-| `Actor.talkColor` for an actor whose table the script returns.
-}
talkColorOf : String -> Result Problem Color.Color
talkColorOf source =
    runWithState source
        |> Result.map (\( table, state ) -> Actor.talkColor state (Actor.make 1000 "Taylor" |> Actor.setZakBehavior table))


{-| The `lock_facing`/`unlock_facing` effects a script queues, after `let
taylor = define_actor("Taylor", {})`.
-}
lockFacingEffects : String -> Result Problem (List HostEffect)
lockFacingEffects source =
    runWithState ("let taylor = define_actor(\"Taylor\", {})\n" ++ source ++ "\nreturn nil")
        |> Result.map (\( _, state ) -> List.filter (\e -> e.name == "lock_facing" || e.name == "unlock_facing") (hostEffects state))
