module Test.Engine.Actor exposing (suite)

import Dict
import Engine.Actor as Actor
import Engine.Natives as Natives
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I exposing (Error(..))
import Zak.Runtime as Runtime exposing (RuntimeError(..), State, Value(..))


{-| A fresh world seeded with both `Engine.Actor.natives` (the natives
under test) and `Engine.Natives.natives` (`define_actor`, needed to build
a fake actor argument for `say_line`/`walk_to`) -- via `initialWorld`/
`runIncremental`, not `run`, since these tests need to inspect
`state.pendingEffects` afterward, not just a script's own return value.
-}
runWithState : String -> Result Error ( Value, State )
runWithState source =
    let
        ( env, state ) =
            I.initialWorld (Dict.union Natives.natives Actor.natives)
    in
    I.runIncremental env state source |> Result.mapError dropRuntimePosition


dropRuntimePosition : Error -> Error
dropRuntimePosition error =
    case error of
        RuntimeError e ->
            RuntimeError (Runtime.dropPosition e)

        SyntaxError _ ->
            error


suite : Test
suite =
    describe "Engine.Actor (say_line/shut_up/walk_to -- queue an Effect, never touch the game directly)"
        [ describe "Actor.say_line(text, actor)" <|
            [ test "queues a say_line effect naming the actor's id and the text" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.say_line("Hi there!", taylor)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            state.pendingEffects
                                |> Expect.equal [ { name = "say_line", args = [ VString "Taylor", VString "Hi there!" ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "wrong first argument type" <|
                \_ ->
                    runWithState "let taylor = define_actor(\"Taylor\", {})\nreturn Actor.say_line(1, taylor)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "String", got = VNumber 1 })))
            , test "an actor argument with no id field is a TypeError, not a crash" <|
                \_ ->
                    case runWithState "return Actor.say_line(\"Hi\", { health = 100 })" of
                        Err (RuntimeError (TypeError { expected })) ->
                            Expect.equal "an actor table (with an id field)" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.say_line(\"Hi\")"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            ]
        , describe "Actor.shut_up()" <|
            [ test "queues a shut_up effect with no arguments" <|
                \_ ->
                    case runWithState "Actor.shut_up()\nreturn nil" of
                        Ok ( _, state ) ->
                            state.pendingEffects |> Expect.equal [ { name = "shut_up", args = [] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.shut_up(1)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 0, got = 1 })))
            ]
        , describe "Actor.walk_to(target, actor)" <|
            [ test "queues a walk_to effect naming the actor's id and the target's x/y" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            Actor.walk_to({ x = 10, y = 20 }, taylor)
                            return nil
                            """
                    of
                        Ok ( _, state ) ->
                            state.pendingEffects
                                |> Expect.equal [ { name = "walk_to", args = [ VNumber 10, VNumber 20, VString "Taylor" ] } ]

                        Err err ->
                            Expect.fail ("expected success, got: " ++ Debug.toString err)
            , test "a target table missing x/y is a TypeError, not a crash" <|
                \_ ->
                    case
                        runWithState
                            """
                            let taylor = define_actor("Taylor", { health = 100 })
                            return Actor.walk_to({ nope = 1 }, taylor)
                            """
                    of
                        Err (RuntimeError (TypeError { expected })) ->
                            Expect.equal "a { x, y } table and an actor table" expected

                        other ->
                            Expect.fail ("expected TypeError, got: " ++ Debug.toString other)
            , test "wrong argument count" <|
                \_ ->
                    runWithState "return Actor.walk_to({ x = 1, y = 2 })"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            ]
        , test "multiple calls accumulate in call order, not reversed" <|
            \_ ->
                case
                    runWithState
                        """
                        let taylor = define_actor("Taylor", { health = 100 })
                        Actor.say_line("first", taylor)
                        Actor.walk_to({ x = 1, y = 2 }, taylor)
                        Actor.shut_up()
                        return nil
                        """
                of
                    Ok ( _, state ) ->
                        List.map .name state.pendingEffects
                            |> Expect.equal [ "say_line", "walk_to", "shut_up" ]

                    Err err ->
                        Expect.fail ("expected success, got: " ++ Debug.toString err)
        , test "the Actor namespace is not part of the language's own stdlib -- absent unless a caller wires Engine.Actor.natives in, unlike Math/String/print/type" <|
            \_ ->
                I.run Dict.empty "return Actor.say_line(\"Hi\", nil)"
                    |> Result.mapError dropRuntimePosition
                    |> Expect.equal (Err (RuntimeError (UndefinedName "Actor")))
        ]
