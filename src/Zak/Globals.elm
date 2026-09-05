module Zak.Globals exposing (natives)

{-| Bare global functions — not grouped into a namespace the way
`Math`/`Array`/`Record`/`String` are, because none of them belong to any
particular category. One module for all of them, rather than one tiny
module per function (`Zak.Print`, `Zak.Type`, ...): namespaced built-ins
get their own file because each is its own bounded, growing family
(`Zak.Array`'s whole build-out, `Zak.String`'s planned growth); ungrouped
globals aren't a family at all, they're just "things with no better home,"
and there'll be more of them over time — `print` and `type` today, more
later — so splitting each into its own one-function file doesn't scale the
way it does for a namespace.

Every language Zak already draws from that has an equivalent of these at
all (Squirrel, Python, Ruby, Lua) exposes them as bare globals too —
JavaScript's namespaced `console.log` is a browser/host API bolted on
afterward, not something in the language itself, so it's not real
counter-precedent.

Exposes `natives`, merged in automatically by `Zak.Interpreter` (along
with `Zak.Math`/`Zak.String`) for `run`/`initialWorld`/`runIncremental` —
nothing needs to import or merge this by hand. `runExpr` is the one entry
point that deliberately does *not* include it.
-}

import Dict exposing (Dict)
import Zak.Runtime exposing (NativeValue(..), RuntimeError(..), State, Value(..))


natives : Dict String NativeValue
natives =
    Dict.fromList
        [ ( "print", NativeFunction printNative )
        , ( "type", NativeFunction typeNative )
        ]


{-| `print(value)` — String-only for now, `TypeError` on anything else,
the same no-coercion strictness `++` already has — rather than inventing
a "stringify any value" mechanism as a side effect of adding this (see
`Zak.String`'s `from` for that). Returns `VNil`: there's nothing
meaningful to hand back, the same convention a bare `return` already uses.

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


{-| `type(value)` — the only way a script can inspect a value's runtime
type at all, since Zak has no exception handling to probe for it
indirectly. A pure function, unlike `print`: no state, no side-effect
channel needed, just a plain classification. Returns a lowercase string,
matching Lua's `type`/Squirrel's `type` exactly (both verified against
their real source, not assumed) — `"nil"`, `"number"`, `"string"`,
`"bool"`, `"array"`, `"function"`, with one deliberate divergence from
both: `"record"`, not `"table"`, since that's what Zak itself calls this
type (see `design/Zak Language Implementation.md`'s "Records" — Zak explicitly
chose not to follow Lua/Squirrel's naming here all the way back at the
start of this design). Lowercase throughout, even though Zak's own
`TypeError` messages capitalize these same names ("expected Array, got
Number") — a deliberate difference in register, not an inconsistency:
`TypeError` reads like a sentence fragment, `type(value)` returns a token
meant for direct `==` comparison against a string literal, matching every
precedent language's own convention for this specific function.
-}
typeNative : State -> List Value -> Result RuntimeError ( Value, State )
typeNative state args =
    case args of
        [ value ] ->
            Ok ( VString (typeName value), state )

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


typeName : Value -> String
typeName value =
    case value of
        VString _ ->
            "string"

        VNumber _ ->
            "number"

        VBool _ ->
            "bool"

        VNil ->
            "nil"

        VArray _ ->
            "array"

        VRecord _ ->
            "record"

        VFunction _ _ _ ->
            "function"

        VNative _ ->
            "function"

        VNativeThread _ ->
            "function"
