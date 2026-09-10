module Test.Room exposing (suite)

import Dict
import Engine exposing (WorldChange(..))
import Engine.Actor as EngineActor
import Engine.Natives as Natives
import Expect
import Room
import Test exposing (Test, describe, test)
import Zak.Interpreter as I
import Zak.Runtime exposing (State, Value)


{-| A fresh world seeded with both `Engine.Natives.natives` (`define_scene`,
needed to build a fake Zak-defined room table) and `Engine.Actor.natives`
(`say_line`, so an `enter`/`exit` body can actually queue an effect) --
mirrors `Test.Actor`'s own `runWithState` helper.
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


suite : Test
suite =
    describe "Room.runEnter / runExit (Zak-first, Elm-closure fallback)"
        [ test "no zakBehavior at all -- falls back to the room's own Elm enter closure" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState "return 1"

                    room =
                        Room.make "Diner"
                            |> Room.setEnterScript (\actorId -> [ ActorSay actorId "elm enter" False ])

                    ( changes, _ ) =
                        Room.runEnter room "$Hero" state
                in
                changes |> Expect.equal [ ActorSay "$Hero" "elm enter" False ]
        , test "no zakBehavior at all -- falls back to the room's own Elm exit closure" <|
            \_ ->
                let
                    ( _, state ) =
                        runWithState "return 1"

                    room =
                        Room.make "Diner"
                            |> Room.setExitScript (\actorId -> [ ActorSay actorId "elm exit" False ])

                    ( changes, _ ) =
                        Room.runExit room "$Hero" state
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
                        Room.make "Diner"
                            |> Room.setEnterScript (\actorId -> [ ActorSay actorId "elm enter" False ])
                            |> Room.setZakBehavior value

                    ( changes, _ ) =
                        Room.runEnter room "$Hero" state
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
                        Room.make "Diner"
                            |> Room.setExitScript (\actorId -> [ ActorSay actorId "elm exit" False ])
                            |> Room.setZakBehavior value

                    ( changes, _ ) =
                        Room.runExit room "$Hero" state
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
                        Room.make "Diner"
                            |> Room.setZakBehavior value

                    ( changes, newState ) =
                        Room.runEnter room "$Hero" state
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
