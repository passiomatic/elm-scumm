module Zak.Globals exposing (natives)

{-| Bare global functions — not grouped into a namespace the way
`Math`/`Array`/`Table`/`String` are, because none of them belong to any
particular category. One module for all of them, rather than one tiny
module per function (`Zak.Print`, `Zak.Type`, ...): namespaced built-ins
get their own file because each is its own bounded, growing family
(`Zak.Array`'s whole build-out, `Zak.String`'s planned growth); ungrouped
globals aren't a family at all, they're just "things with no better home,"
and there'll be more of them over time — `print`/`debug`/`info`/`warning`/
`error`/`type` today, more later — so splitting each into its own
one-function file doesn't scale the way it does for a namespace.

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
import Zak.Runtime exposing (LogLevel(..), NativeValue(..), RuntimeError(..), State, Value(..))


natives : Dict String NativeValue
natives =
    Dict.fromList
        [ ( "print", NativeFunction (logNative LogPrint) )
        , ( "debug", NativeFunction (logNative LogDebug) )
        , ( "info", NativeFunction (logNative LogInfo) )
        , ( "warning", NativeFunction (logNative LogWarning) )
        , ( "error", NativeFunction (logNative LogError) )
        , ( "type", NativeFunction typeNative )
        ]


{-| `print(value)`/`debug(value)`/`info(value)`/`warning(value)`/
`error(value)` — one native, parameterized over which `LogLevel` it tags
its message with, since the five differ in nothing else: String-only,
`TypeError` on anything else (the same no-coercion strictness `++`
already has — rather than inventing a "stringify any value" mechanism as
a side effect of adding this, see `Zak.String`'s `from` for that), and
`VNil` back (there's nothing meaningful to hand back, the same convention
a bare `return` already uses).

**No `Debug.log` anymore** — this used to be `print`'s whole
implementation, and it was a real, temporary stand-in, not a finished
design: `Debug.log` cannot survive an optimized build (`elm make
--optimize` is a hard compile error on any code that still contains it),
so it had to be replaced before Zak could ship in a real game. The deeper
problem it papered over — every native function's signature (`State ->
List Value -> Result RuntimeError ( Value, State )`) is a pure
transformation of interpreter state, with no channel at all to
communicate anything to the outside world — is what `State.pendingLogs`
(`Zak.Runtime`) now actually solves: this native's *entire* job is
appending one `LogEntry` to that list and returning, still fully pure.
Turning a queued `LogEntry` into a real `console.log`/`console.debug`/
`console.info`/`console.warn`/`console.error` call is `Zak.Interpreter.
drainLogs` and, past that, the embedder's own job (a port, e.g.
`Tools/ZakRunner.elm`) — never this module's, and never anything a native
function could do directly no matter what it stashed in `State` (see
`pendingLogs`'s own doc in `Zak.Runtime` for why this needed genuinely
different machinery than `Threading`'s `state.threads`, not just a
same-shaped copy of it).
-}
logNative : LogLevel -> State -> List Value -> Result RuntimeError ( Value, State )
logNative level state args =
    case args of
        [ VString s ] ->
            Ok ( VNil, { state | pendingLogs = state.pendingLogs ++ [ { level = level, message = s } ] } )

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
`"bool"`, `"array"`, `"function"`, `"table"`. `"table"` is a deliberate
*re*-alignment with Lua/Squirrel's own naming, not the original choice:
this type used to be called `"record"` specifically to read as Zak's own
concept rather than borrowed table terminology, but that backfired in the
other direction — a `record` reads as an invitation to expect Elm-record
semantics (fixed fields, no `Table.set` mutation, no `member?` probing)
that this type deliberately doesn't have, so `table` — genuinely
unfamiliar to nobody, and carrying no such false promise — wins instead
(see `design/Zak Language Implementation.md`'s "Tables"). Lowercase
throughout, even though Zak's own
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

        VTable _ ->
            "table"

        VFunction _ _ _ ->
            "function"

        VNative _ ->
            "function"

        VNativeThread _ ->
            "function"
