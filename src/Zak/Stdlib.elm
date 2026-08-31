module Zak.Stdlib exposing (natives, run, runExpr)

{-| `design/Zak Built-in Functions.md`'s `Math`, `String`, and the bare
globals (`print`, `type`, ...) — merged with whatever the embedding game
wires up itself — guaranteed present in every Zak program. `Array`/
`Record` are *also* part of `design/Zak Built-in Functions.md`, and just
as unconditional, but they're guaranteed by `Zak.Interpreter` itself
(seeded straight into `initialState`, see that module's own doc for why)
rather than by this module — `.field`/`[index]` need to share an
implementation with `Record.get`/`Array.get` directly, which only works if
they live in the same module as the evaluator itself; none of `Math`/
`Zak.Globals`/`String` has such a need, so all three stay here.

**Use `run`/`runExpr` here, not `Zak.Interpreter.run`/`runExpr` directly,**
for any real caller (a game, a tool like `ZakRunner`) — going straight to
`Zak.Interpreter` still gets you `Array`/`Record`, but skips `Math`/
`print`/`type`/`String` entirely, silently, since `Zak.Interpreter` has no
way to know `design/Zak Built-in Functions.md` exists beyond what it seeds
itself. `Zak.Interpreter`'s own `run`/`runExpr` stay useful for testing
the interpreter in isolation (see `Test.Zak.Interpreter`) precisely
*because* they don't carry that opinion — this module is what adds it.

A caller-supplied native can never shadow `Math`/`print`/`type`/`String`
at this layer (the merge order below ensures it) — same protection
`Array`/`Record`/`true`/`false`/`nil` already have inside
`Zak.Interpreter` itself, just one level up. A *script* can still shadow
any of them locally with its own `let`, same as any other global; this
only stops a native-Elm-code caller from redefining what they mean for
every script it runs.
-}

import Dict exposing (Dict)
import Zak.Globals as Globals
import Zak.Interpreter as Interpreter exposing (Error, NativeValue, Value)
import Zak.Math as Math
import Zak.String as ZakString


{-| `gameNatives` merged with `Math`/`Zak.Globals`/`String`, those three
winning any name collision (`Dict.union` prefers its first argument's
keys).
-}
natives : Dict String NativeValue -> Dict String NativeValue
natives gameNatives =
    Dict.union (Dict.union (Dict.union Math.natives Globals.natives) ZakString.natives) gameNatives


run : Dict String NativeValue -> String -> Result Error Value
run gameNatives source =
    Interpreter.run (natives gameNatives) source


runExpr : Dict String NativeValue -> String -> Result Error Value
runExpr gameNatives source =
    Interpreter.runExpr (natives gameNatives) source
