module Zak.Print exposing (natives)

{-| `print(value)` — a single bare global, not grouped into a namespace the
way `Math`/`Array`/`Record` are: it doesn't belong to any particular
category, and every language Zak already draws from that has it at all
(Squirrel, Python, Ruby, Lua) exposes it as a bare global too — JavaScript's
namespaced `console.log` is a browser/host API bolted on afterward, not
something in the language itself, so it's not real counter-precedent.

String-only for now — `TypeError` on anything else, the same no-coercion
strictness `++` already has — rather than inventing a "stringify any
value" mechanism as a side effect of adding this. Returns `VNil`: there's
nothing meaningful to hand back, the same convention a bare `return`
already uses.

**Implemented with `Debug.log`, which is a real, temporary stand-in, not
a finished design.** `Debug.log` cannot survive an optimized build —
`elm make --optimize` is a hard compile error on any code that still
contains it — so this has to be replaced before Zak ships in a real game,
not just polished later. It also papers over a bigger, unsolved problem:
every native function's signature (`State -> List Value -> Result
RuntimeError ( Value, State )`) is a pure transformation of interpreter
state with no channel at all to communicate anything to the outside world
(the embedding game, a console, a UI) — `print` is the first built-in
that actually wants to *do* something external rather than compute a
value, and `walk_to`/`say_line` (sketched in `design/Overview.md`) will
hit the same wall. Revisiting that — probably some kind of pending-effects
value threaded through `State` — is future work, not something this
module attempts.
-}

import Dict exposing (Dict)
import Zak.Interpreter exposing (NativeValue(..), RuntimeError(..), State, Value(..))


natives : Dict String NativeValue
natives =
    Dict.singleton "print" (NativeFunction printNative)


printNative : State -> List Value -> Result RuntimeError ( Value, State )
printNative state args =
    case args of
        [ VString s ] ->
            let
                _ =
                    Debug.log "Zak" s
            in
            Ok ( VNil, state )

        [ other ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })
