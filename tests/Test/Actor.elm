module Test.Actor exposing (suite)

import Actor
import Dict exposing (Dict)
import Engine exposing (Actor, Verb(..), WorldChange(..))
import Engine.Actor as EngineActor
import Engine.Natives as Natives
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I
import Zak.Runtime exposing (State, Value(..))


{-| A fresh world seeded with both `Engine.Natives.natives` (`define_actor`,
needed to build a fake Zak-defined actor table) and `Engine.Actor.natives`
(`say_line`/`shut_up`/`walk_to`, so a verb body can actually queue an
effect) -- mirrors `Test.Engine.Actor`'s own `runWithState` helper.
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


{-| A bare `Actor.make`-built actor, with `zakState` supplied separately --
`runScript`'s widened context needs both `actors` and `zakState`, matching
its own new type signature.
-}
context : State -> Dict String Actor -> { actors : Dict String Actor, zakState : State }
context zakState actors =
    { actors = actors, zakState = zakState }


suite : Test
suite =
    describe "Actor.runScript (Zak-first, Elm-closure fallback)"
        [ test "a Zak-defined verb function runs instead of the Elm closure" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_talkto = function(self):
                                    Actor.say_line("Hello!", self)
                                    return nil
                                end
                            })
                            """

                    actor =
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    ( changes, _ ) =
                        Actor.runScript Talk actor (context state (Dict.singleton "Taylor" actor))
                in
                changes |> Expect.equal [ ActorSay "Taylor" "Hello!" False ]
        , test "zakBehavior = Nothing still runs the old Elm closure -- zero regression for every existing actor" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState "return 1"

                    actor =
                        Actor.make "Taylor" "Taylor"

                    ( changes, _ ) =
                        Actor.runScript Look actor (context state (Dict.singleton "Taylor" actor))
                in
                changes |> Expect.equal [ ActorSay Actor.heroId actor.description True ]
        , test "a Zak table that doesn't define the invoked verb falls back to the Elm closure too, not an error" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_talkto = function(self): return nil end
                            })
                            """

                    actor =
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    ( changes, _ ) =
                        Actor.runScript Look actor (context state (Dict.singleton "Taylor" actor))
                in
                changes |> Expect.equal [ ActorSay Actor.heroId actor.description True ]
        , test "a verb body raising a RuntimeError becomes a ScriptError, and zakState is left as it was before the call" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_talkto = function(self): return this_name_is_undefined end
                            })
                            """

                    actor =
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    ( changes, newZakState ) =
                        Actor.runScript Talk actor (context state (Dict.singleton "Taylor" actor))
                in
                Expect.all
                    [ \_ ->
                        case changes of
                            [ ScriptError message ] ->
                                String.contains "UndefinedName" message |> Expect.equal True

                            other ->
                                Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
                    , \_ -> newZakState |> Expect.equal state
                    ]
                    ()
        , test "a verb body suspending directly (not inside Thread.start) becomes a ScriptError wrapping SuspendedNotAllowed" <|
            \_ ->
                let
                    ( value, state ) =
                        runWithState
                            """
                            return define_actor("Taylor", {
                                verb_talkto = function(self):
                                    Thread.wait_for(1.0)
                                    return nil
                                end
                            })
                            """

                    actor =
                        Actor.make "Taylor" "Taylor" |> Actor.setZakBehavior value

                    ( changes, _ ) =
                        Actor.runScript Talk actor (context state (Dict.singleton "Taylor" actor))
                in
                case changes of
                    [ ScriptError message ] ->
                        String.contains "SuspendedNotAllowed" message |> Expect.equal True

                    other ->
                        Expect.fail ("expected a single ScriptError, got: " ++ Debug.toString other)
        ]
