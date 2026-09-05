module Test.Zak.Threading exposing (suite)

{-| Exercises the suspend/resume scheduler this session's redesign added:
`Threading.start_thread`/`Threading.start_global_thread` (spawn, run
synchronously to the first suspend point, never block the caller),
`Threading.yield_here`/`Threading.yield_time`/`Threading.yield_while_running`
(the three primitives that actually suspend), and `Zak.Interpreter.tick`
(the once-per-frame scheduler step that resumes them). Uses
`initialWorld`/`runIncremental` directly (not the simpler `run`)
specifically to get at the returned `State` afterward — inspecting
`state.threads` and, for the "did the resumed code really run" checks,
reading a Zak record's own field back out of `state.heap` directly, since
a script's own return value only captures a snapshot at the moment it
returns, before any later `tick` has run.
-}

import Dict
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I exposing (tick)
import Zak.Runtime exposing (RuntimeError(..), Value(..))


{-| Runs `source` against a fresh world (no caller-supplied natives — the
threading primitives are already unconditional in `initialWorld`, same
tier as `Math`/`String`/`print`/`type`), returning both the top-level
script's own return value and the resulting `State`, so tests can inspect
`state.threads`/`state.heap` afterward.
-}
runWithState : String -> Result I.Error ( Value, Zak.Runtime.State )
runWithState source =
    let
        ( env, state ) =
            I.initialWorld Dict.empty
    in
    I.runIncremental env state source


{-| Reads a `VRecord`'s own `field` back out of `state.heap` directly —
used to check what a `start_thread`-spawned body actually did *after*
being resumed by `tick`, since the top-level script's own return value
only reflects a snapshot taken before any tick ever ran.
-}
readRecordField : Zak.Runtime.State -> Value -> String -> Maybe Value
readRecordField state record field =
    case record of
        VRecord id ->
            Dict.get id state.heap |> Maybe.andThen (Dict.get field)

        _ ->
            Nothing


suite : Test
suite =
    describe "Zak.Threading (Threading.start_thread/start_global_thread/yield_*/tick)"
        [ test "start_thread runs its closure synchronously up to its first suspend, without blocking the caller" <|
            \_ ->
                -- `log.value` records execution order: the spawned thread's
                -- body appends "A" then suspends on `yield_time`; only then
                -- does the *caller* (the top-level script) get to run its
                -- own next statement, appending "B" -- confirming
                -- `start_thread` itself never blocks, and that the spawned
                -- body really did run immediately, not lazily.
                case
                    runWithState """let log = { value = "" }
Threading.start_thread(function():
    log.value = log.value ++ "A"
    Threading.yield_time(1.0)
    log.value = log.value ++ "C"
end)
log.value = log.value ++ "B"
return log"""
                of
                    Ok ( result, state ) ->
                        Expect.equal (Just (VString "AB")) (readRecordField state result "value")

                    Err err ->
                        Expect.fail ("expected success, got: " ++ Debug.toString err)
        , test "start_thread's own result is always the new thread id, never Suspended" <|
            \_ ->
                case runWithState "return Threading.start_thread(function(): Threading.yield_time(1.0) end)" of
                    Ok ( VNumber _, _ ) ->
                        Expect.pass

                    other ->
                        Expect.fail ("expected a thread id (VNumber), got: " ++ Debug.toString other)
        , test "a suspended thread is registered in state.threads until it finishes" <|
            \_ ->
                case runWithState "Threading.start_thread(function(): Threading.yield_time(1.0) end)\nreturn nil" of
                    Ok ( _, state ) ->
                        Expect.equal 1 (Dict.size state.threads)

                    Err err ->
                        Expect.fail ("expected success, got: " ++ Debug.toString err)
        , test "a thread with nothing left to suspend on isn't registered at all" <|
            \_ ->
                case runWithState "Threading.start_thread(function(): 1 + 1 end)\nreturn nil" of
                    Ok ( _, state ) ->
                        Expect.equal 0 (Dict.size state.threads)

                    Err err ->
                        Expect.fail ("expected success, got: " ++ Debug.toString err)
        , test "tick resumes a yield_time thread once enough seconds have elapsed, and not before" <|
            \_ ->
                case
                    runWithState """let log = { value = "" }
Threading.start_thread(function():
    Threading.yield_time(1.0)
    log.value = log.value ++ "resumed"
end)
return log"""
                of
                    Err err ->
                        Expect.fail ("expected success, got: " ++ Debug.toString err)

                    Ok ( result, state0 ) ->
                        let
                            ( state1, _ ) =
                                tick 0.5 state0

                            stillWaiting =
                                readRecordField state1 result "value"

                            ( state2, _ ) =
                                tick 0.6 state1

                            afterEnoughTime =
                                readRecordField state2 result "value"
                        in
                        Expect.all
                            [ \_ -> Expect.equal (Just (VString "")) stillWaiting
                            , \_ -> Expect.equal (Just (VString "resumed")) afterEnoughTime
                            , \_ -> Expect.equal 0 (Dict.size state2.threads)
                            ]
                            ()
        , test "yield_here counts scheduler ticks, not elapsed time" <|
            \_ ->
                case runWithState "Threading.start_thread(function(): Threading.yield_here(3) end)\nreturn nil" of
                    Err err ->
                        Expect.fail ("expected success, got: " ++ Debug.toString err)

                    Ok ( _, state0 ) ->
                        let
                            ( state1, _ ) =
                                tick 100.0 state0

                            ( state2, _ ) =
                                tick 100.0 state1

                            ( state3, _ ) =
                                tick 100.0 state2
                        in
                        Expect.all
                            [ \_ -> Expect.equal 1 (Dict.size state1.threads)
                            , \_ -> Expect.equal 1 (Dict.size state2.threads)
                            , \_ -> Expect.equal 0 (Dict.size state3.threads)
                            ]
                            ()
        , test "yield_while_running suspends one thread until a second, independent thread finishes" <|
            \_ ->
                case
                    runWithState """let log = { value = "" }
let slow_id = Threading.start_thread(function(): Threading.yield_time(1.0) end)
Threading.start_thread(function():
    Threading.yield_while_running(slow_id)
    log.value = log.value ++ "done"
end)
return log"""
                of
                    Err err ->
                        Expect.fail ("expected success, got: " ++ Debug.toString err)

                    Ok ( result, state0 ) ->
                        let
                            beforeSlowFinishes =
                                readRecordField state0 result "value"

                            ( state1, _ ) =
                                tick 2.0 state0

                            afterSlowFinishes =
                                readRecordField state1 result "value"
                        in
                        Expect.all
                            [ \_ -> Expect.equal (Just (VString "")) beforeSlowFinishes
                            , \_ -> Expect.equal (Just (VString "done")) afterSlowFinishes
                            , \_ -> Expect.equal 0 (Dict.size state1.threads)
                            ]
                            ()
        , test "yield_time called directly at the top level (not inside start_thread) is a runtime error, not a silent suspend" <|
            \_ ->
                case runWithState "Threading.yield_time(1.0)\nreturn nil" of
                    Err (I.RuntimeError SuspendedNotAllowed) ->
                        Expect.pass

                    other ->
                        Expect.fail ("expected SuspendedNotAllowed, got: " ++ Debug.toString other)
        , test "yield_here called from a plain expression position (not a bare statement) is also SuspendedNotAllowed" <|
            \_ ->
                case runWithState "Threading.start_thread(function(): let x = Threading.yield_here(1) end)\nreturn nil" of
                    Err (I.RuntimeError SuspendedNotAllowed) ->
                        Expect.pass

                    other ->
                        Expect.fail ("expected SuspendedNotAllowed, got: " ++ Debug.toString other)
        ]
