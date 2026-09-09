module Test.Zak.Globals exposing (suite)

import Dict
import Expect
import Test exposing (Test, describe, test)
import Zak.Globals as Globals
import Zak.Interpreter as I exposing (Error(..))
import Zak.Runtime as Runtime exposing (LogLevel(..), RuntimeError(..), State, Value(..))


{-| The bare globals (`print`/`debug`/`info`/`warning`/`error`/`type`) are
seeded by `Zak.Interpreter.run` itself now, automatically — no natives
need passing in here at all.

Strips any `AtPosition` a `RuntimeError` comes back wrapped in
(`Runtime.dropPosition`) — this suite pins down *which* `RuntimeError`
each case produces, the same as before position-tracking existed; *where*
it happened is a different, orthogonal thing, exercised by
`Test.Zak.Interpreter`'s own dedicated position-tracking tests instead,
not re-asserted at every call site here.
-}
run : String -> Result Error Value
run source =
    I.run Dict.empty source |> Result.mapError dropRuntimePosition


dropRuntimePosition : Error -> Error
dropRuntimePosition error =
    case error of
        RuntimeError e ->
            RuntimeError (Runtime.dropPosition e)

        SyntaxError _ ->
            error


{-| `runExpr` deliberately does *not* auto-include them (see
`Zak.Interpreter`'s own doc) — so unlike `run` above, this still has to
pass `Globals.natives` in by hand to exercise `print`/`type` here.
-}
runExpr : String -> Result Error Value
runExpr =
    I.runExpr Globals.natives


{-| Same pattern `Test.Zak.Threading`'s own `runWithState` uses, for the
same reason: `run`/`runExpr` above both discard `State`, but the logging
tests below need to inspect `state.pendingLogs` directly, not just a
script's own return value.
-}
runWithState : String -> Result Error ( Value, State )
runWithState source =
    let
        ( env, state ) =
            I.initialWorld Dict.empty
    in
    I.runIncremental env state source


suite : Test
suite =
    describe "Zak.Globals"
        [ describe "print" <|
            [ test "printing a string returns nil" <|
                \_ -> run "return print(\"Hi there!\")" |> Expect.equal (Ok VNil)
            , test "wrong argument type" <|
                \_ ->
                    run "return print(1)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "String", got = VNumber 1 })))
            , test "wrong argument count" <|
                \_ ->
                    run "return print(\"a\", \"b\")"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 2 })))
            , test "a script can still shadow print itself with its own let, same as any other global" <|
                \_ ->
                    run "let print = function(s): return 999 end\nreturn print(\"hi\")"
                        |> Expect.equal (Ok (VNumber 999))
            ]
        , describe "debug/info/warning/error (same shape as print, one shared logNative parameterized by level — see 'logging queues a LogEntry' below for the part that's actually new)" <|
            [ test "debug returns nil" <| \_ -> run "return debug(\"x\")" |> Expect.equal (Ok VNil)
            , test "info returns nil" <| \_ -> run "return info(\"x\")" |> Expect.equal (Ok VNil)
            , test "warning returns nil" <| \_ -> run "return warning(\"x\")" |> Expect.equal (Ok VNil)
            , test "error returns nil" <| \_ -> run "return error(\"x\")" |> Expect.equal (Ok VNil)
            , test "wrong argument type, using debug as the representative case" <|
                \_ ->
                    run "return debug(1)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "String", got = VNumber 1 })))
            , test "wrong argument count, using warning as the representative case" <|
                \_ ->
                    run "return warning(\"a\", \"b\")"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 2 })))
            , test "a script can shadow any of them with its own let, using error as the representative case" <|
                \_ ->
                    run "let error = function(s): return 999 end\nreturn error(\"hi\")"
                        |> Expect.equal (Ok (VNumber 999))
            ]
        , describe "logging queues a LogEntry in state.pendingLogs, drained via Zak.Interpreter.drainLogs — no Debug.log anywhere anymore" <|
            [ test "print tags its entry LogPrint" <|
                \_ ->
                    case runWithState "print(\"hi\")\nreturn nil" of
                        Ok ( _, state ) ->
                            state.pendingLogs |> Expect.equal [ { level = LogPrint, message = "hi" } ]

                        Err error ->
                            Expect.fail ("expected success, got: " ++ Debug.toString error)
            , test "debug/info/warning/error each tag their entry with their own LogLevel" <|
                \_ ->
                    case runWithState "debug(\"a\")\ninfo(\"b\")\nwarning(\"c\")\nerror(\"d\")\nreturn nil" of
                        Ok ( _, state ) ->
                            state.pendingLogs
                                |> Expect.equal
                                    [ { level = LogDebug, message = "a" }
                                    , { level = LogInfo, message = "b" }
                                    , { level = LogWarning, message = "c" }
                                    , { level = LogError, message = "d" }
                                    ]

                        Err error ->
                            Expect.fail ("expected success, got: " ++ Debug.toString error)
            , test "multiple calls accumulate in call order, not reversed" <|
                \_ ->
                    case runWithState "print(\"first\")\nprint(\"second\")\nprint(\"third\")\nreturn nil" of
                        Ok ( _, state ) ->
                            List.map .message state.pendingLogs |> Expect.equal [ "first", "second", "third" ]

                        Err error ->
                            Expect.fail ("expected success, got: " ++ Debug.toString error)
            , test "nothing is queued if no logging native was ever called" <|
                \_ ->
                    case runWithState "return 1" of
                        Ok ( _, state ) ->
                            state.pendingLogs |> Expect.equal []

                        Err error ->
                            Expect.fail ("expected success, got: " ++ Debug.toString error)
            , test "drainLogs returns the queued entries and clears the queue" <|
                \_ ->
                    case runWithState "print(\"a\")\nprint(\"b\")\nreturn nil" of
                        Ok ( _, state ) ->
                            let
                                ( drained, state1 ) =
                                    I.drainLogs state
                            in
                            Expect.all
                                [ \_ -> List.map .message drained |> Expect.equal [ "a", "b" ]
                                , \_ -> state1.pendingLogs |> Expect.equal []
                                ]
                                ()

                        Err error ->
                            Expect.fail ("expected success, got: " ++ Debug.toString error)
            , test "a second drainLogs call after an empty run returns nothing — the queue doesn't leak entries from a previous drain" <|
                \_ ->
                    case runWithState "print(\"only once\")\nreturn nil" of
                        Ok ( _, state ) ->
                            let
                                ( _, state1 ) =
                                    I.drainLogs state

                                ( secondDrain, _ ) =
                                    I.drainLogs state1
                            in
                            secondDrain |> Expect.equal []

                        Err error ->
                            Expect.fail ("expected success, got: " ++ Debug.toString error)
            ]
        , describe "type (a pure classification — the only possible error is arity)" <|
            [ test "string" <| \_ -> runExpr "type(\"hi\")" |> Expect.equal (Ok (VString "string"))
            , test "number" <| \_ -> runExpr "type(1)" |> Expect.equal (Ok (VString "number"))
            , test "bool" <|
                \_ ->
                    Expect.all
                        [ \_ -> runExpr "type(true)" |> Expect.equal (Ok (VString "bool"))
                        , \_ -> runExpr "type(false)" |> Expect.equal (Ok (VString "bool"))
                        ]
                        ()
            , test "nil" <| \_ -> runExpr "type(nil)" |> Expect.equal (Ok (VString "nil"))
            , test "array" <| \_ -> runExpr "type([1, 2, 3])" |> Expect.equal (Ok (VString "array"))
            , test "table — matching Lua/Squirrel's own naming, not the \"record\" this type used to be called (see Zak.Globals's own doc for why)" <|
                \_ -> runExpr "type({ x = 1 })" |> Expect.equal (Ok (VString "table"))
            , test "function" <|
                \_ -> runExpr "type(function(): end)" |> Expect.equal (Ok (VString "function"))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "type(1, 2)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 2 })))
            , test "the motivating case: branching on a value's type" <|
                \_ ->
                    run
                        """
                        let value = "hhh"
                        if type(value) == "string":
                            return 1
                        end
                        if type(value) == "number":
                            return 2
                        end
                        return 3
                        """
                        |> Expect.equal (Ok (VNumber 1))
            , test "a script can still shadow type itself with its own let, same as any other global" <|
                \_ ->
                    run "let type = function(v): return 999 end\nreturn type(1)"
                        |> Expect.equal (Ok (VNumber 999))
            ]
        ]
