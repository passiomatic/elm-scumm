module Zak.Threading exposing (natives)

{-| `yield_here`/`yield_time`/`yield_while_running` — the three primitives
that actually suspend the *calling* thread, kept in their own module
(named after Python's own `threading` module) since, unlike
`start_thread`/`start_global_thread`, none of them need to call back into
`Zak.Interpreter` (no `callFunction`/`execBlock` involved) — they just
construct a `Suspended` value directly and hand it back, so they're free
of the circular-import constraint that keeps `start_thread`/
`start_global_thread` living in `Zak.Interpreter` itself (see that
module's own doc for the full reasoning).

Named in Zak's own snake_case convention, not Dinky's original camelCase
(`breakhere`/`breaktime`/`breakwhile*`) — see `design/Dinky Findings.md`'s
own coroutine findings for why these exist at all, and why the "break"
naming was deliberately dropped in favor of "yield" here: Zak already
uses `break`/`Break` for loop-exit, an unrelated, much more common
meaning than the SCUMM-family "pause this script's time-slice" one the
original name carries — keeping both meanings on the same word in the
same language was confusing enough to fix while redesigning this, rather
than porting the name unexamined.

Exposes `natives`, merged by `Zak.Interpreter` alongside its own
`start_thread`/`start_global_thread` into one `Threading` namespace record
(`Threading.yield_here(...)`, `Threading.start_thread(...)`, ...) — see
`Zak.Interpreter`'s own `threadingNatives` doc for why that wrapping has
to happen there, one level up from `natives` here, rather than in this
module.
-}

import Dict exposing (Dict)
import Zak.Runtime exposing (NativeValue(..), Outcome(..), RuntimeError(..), State, Value(..), WaitCondition(..))


natives : Dict String NativeValue
natives =
    Dict.fromList
        [ ( "yield_here", NativeThreadFunction yieldHere )
        , ( "yield_time", NativeThreadFunction yieldTime )
        , ( "yield_while_running", NativeThreadFunction yieldWhileRunning )
        ]


{-| `Threading.yield_here(n)` — suspend the current thread for exactly `n` scheduler
ticks (`Zak.Interpreter.tick` calls), regardless of how much wall-clock
time each tick actually took — the frame-count counterpart to
`yield_time`'s wall-clock one. `n` must already be a whole number, the
same `NotAnInteger`-style strictness `Array`'s own index arguments already
have (see `Zak.Interpreter.wholeNumberIndex`) — a fractional "wait 2.5
frames" has no sensible meaning.

Only ever produces `Suspended`, never `Done` — the whole point of calling
this is to suspend — with a trivial `resume` (`Done VNil`): once
`Zak.Interpreter.tick` decides the wait condition is satisfied, there's
nothing left for this call itself to do, only whatever statement came
after it in the caller's own script.

Doesn't itself check "am I inside a thread body" the way the real
engine's own `sqthread(v)`-fails-on-root-VM guard does — it doesn't need
to: `Zak.Interpreter.execStatement`'s `ExprStatement (Call ...)` case is
the *only* context that preserves a `Suspended` result at all (every
other context — a plain expression, an `Array.map` callback, a top-level
script's own statements reaching `Zak.Interpreter.runIncremental`)
collapses one into a `SuspendedNotAllowed` error via `Zak.Runtime.requireDone`
or `runIncremental` itself. So calling `yield_here` from anywhere that
isn't a `Threading.start_thread`-spawned body's own top-level statement
already surfaces as that same error, just reported from wherever the
`Suspended` got rejected rather than from here.
-}
yieldHere : State -> List Value -> Result RuntimeError ( Outcome Value, State )
yieldHere state args =
    case args of
        [ VNumber n ] ->
            let
                rounded =
                    round n
            in
            if toFloat rounded == n then
                Ok ( Suspended (Frames rounded) (\s -> Ok ( Done VNil, s )), state )

            else
                Err (NotAnInteger { index = n })

        [ other ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Threading.yield_time(seconds)` — suspend the current thread until at least
`seconds` of elapsed tick time (summed `dt` across `Zak.Interpreter.tick`
calls) have passed. `seconds` may be fractional, unlike `yield_here`'s `n`
— there's no "whole seconds" restriction the way there is for a frame
count.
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


{-| `Threading.yield_while_running(thread_id)` — suspend the current thread
until the thread named by `thread_id` (a value previously returned by
`Threading.start_thread`/`Threading.start_global_thread`) is no longer
running. The one
generic "wait on something else" primitive kept in this pass — see
`design/Dinky Findings.md`'s note on why game-specific wait conditions
(is this actor still walking, still talking, ...) are deliberately
deferred rather than folded in here.

`thread_id` must already be a whole number — the same strictness
`yield_here`'s own `n` has — but an *unknown* id (already finished, or
never valid) isn't an error: it means "that thread isn't running," so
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
