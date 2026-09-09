module Zak.Thread exposing (natives)

{-| `yield_time`/`yield_while_running` — the two primitives that actually
suspend the *calling* thread, kept in their own module (named after
Python's own `threading` module) since, unlike `start_thread`/
`start_global_thread`, neither needs to call back into `Zak.Interpreter`
(no `callFunction`/`execBlock` involved) — they just construct a
`Suspended` value directly and hand it back, so they're free of the
circular-import constraint that keeps `start_thread`/`start_global_thread`
living in `Zak.Interpreter` itself (see that module's own doc for the
full reasoning).

Named in Zak's own snake_case convention, not Dinky's original camelCase
(`breakhere`/`breaktime`/`breakwhile*`) — see `design/Dinky Findings.md`'s
own coroutine findings for why these exist at all, and why the "break"
naming was deliberately dropped in favor of "yield" here: Zak already
uses `break`/`Break` for loop-exit, an unrelated, much more common
meaning than the SCUMM-family "pause this script's time-slice" one the
original name carries — keeping both meanings on the same word in the
same language was confusing enough to fix while redesigning this, rather
than porting the name unexamined.

Deliberately doesn't have a frame-counted `yield_here(n)` sibling
(`breakhere`'s own would-be port): checked directly against the real
DeloresDev `.dinky` source (49 files) before deciding, and `breakhere` is
used **zero** times anywhere in the actual game, versus `breaktime` at
166 uses — real precedent didn't support keeping a whole-number,
tick-counted wait primitive as a first-class citizen, so it was dropped
rather than ported unexamined. `yield_time(seconds)` alone covers every
real "wait" case this reference material actually shows.

Module itself is named `Zak.Thread` (not the elder `Zak.Threading`, which
this replaced) to match the Zak-visible namespace it feeds directly:
`Thread.yield_time(...)`, `Thread.start_thread(...)`, etc — see
`design/Zak Built-in Functions.md`'s own "Decided: `Threading` renamed to
`Thread`" note for why.

Exposes `natives`, merged by `Zak.Interpreter` alongside its own
`start_thread`/`start_global_thread` into one `Thread` namespace table
(`Thread.yield_time(...)`, `Thread.start_thread(...)`, ...) — see
`Zak.Interpreter`'s own `threadNatives` doc for why that wrapping has
to happen there, one level up from `natives` here, rather than in this
module.
-}

import Dict exposing (Dict)
import Zak.Runtime exposing (NativeValue(..), Outcome(..), RuntimeError(..), State, Value(..), WaitCondition(..))


natives : Dict String NativeValue
natives =
    Dict.fromList
        [ ( "yield_time", NativeThreadFunction yieldTime )
        , ( "yield_while_running", NativeThreadFunction yieldWhileRunning )
        ]


{-| `Thread.yield_time(seconds)` — suspend the current thread until at least
`seconds` of elapsed tick time (summed `dt` across `Zak.Interpreter.tick`
calls) have passed. `seconds` may be fractional.
-}
yieldTime : State -> List Value -> Result RuntimeError ( Outcome Value, State )
yieldTime state args =
    case args of
        [ VNumber seconds ] ->
            Ok ( Suspended (Seconds seconds) (\s -> Ok ( Done VNil, s )), state )

        [ other ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Thread.yield_while_running(thread_id)` — suspend the current thread
until the thread named by `thread_id` (a value previously returned by
`Thread.start_thread`/`Thread.start_global_thread`) is no longer
running. The one
generic "wait on something else" primitive kept in this pass — see
`design/Dinky Findings.md`'s note on why game-specific wait conditions
(is this actor still walking, still talking, ...) are deliberately
deferred rather than folded in here.

`thread_id` must already be a whole number — the same `NotAnInteger`-style
strictness `Array`'s own index arguments already have — but an *unknown*
id (already finished, or never valid) isn't an error: it means "that
thread isn't running," so
this resolves immediately (`Suspended` with a wait condition that's
already satisfied on the very next tick, rather than a hard failure) —
matching the spirit of `Array.get_default`'s "soften a missing lookup,
not a wrong type" split.
-}
yieldWhileRunning : State -> List Value -> Result RuntimeError ( Outcome Value, State )
yieldWhileRunning state args =
    case args of
        [ VNumber idFloat ] ->
            let
                rounded =
                    round idFloat
            in
            if toFloat rounded == idFloat then
                Ok ( Suspended (ThreadRunning rounded) (\s -> Ok ( Done VNil, s )), state )

            else
                Err (NotAnInteger { index = idFloat })

        [ other ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })
