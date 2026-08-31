module Zak.Stdlib exposing (natives, run, runExpr)

{-| Everything documented in `design/Zak Built-in Functions.md` — right now
`Zak.Math` and `Zak.Array` — merged into one `natives` dict and guaranteed
present in every Zak program, regardless of what (if anything) the embedding
game wires up itself. This is the layer that makes that guarantee: nothing
in `design/Zak Built-in Functions.md` is optional the way a game-specific
native (a hypothetical `walk_to`, `say_line`, ...) is, so a caller shouldn't
have to remember to union `Zak.Math.natives`/`Zak.Array.natives` in by hand
every time it wants to run a Zak program — that was the actual gap this
module closes (`ZakRunner` used to do exactly that manually).

**Use `run`/`runExpr` here, not `Zak.Interpreter.run`/`runExpr` directly,**
for any real caller (a game, a tool like `ZakRunner`) — going straight to
`Zak.Interpreter` skips this guarantee entirely, silently, since it has no
way to know `design/Zak Built-in Functions.md` exists. `Zak.Interpreter`'s
own `run`/`runExpr` stay useful for testing the interpreter in isolation
(see `Test.Zak.Interpreter`) precisely *because* they don't carry this
opinion — this module is what adds it.

This has to be a separate module rather than folded into `Zak.Interpreter`
itself: `Zak.Math`/`Zak.Array` both need `Zak.Interpreter`'s `State`/`Value`/
`NativeValue` to define their natives at all, so if `Zak.Interpreter`
imported them back (to bake their natives into `initialState` the way
`true`/`false`/`nil` are), that would be a circular import, which Elm
doesn't allow. Depending on all three from one layer above avoids that.

A caller-supplied native can never shadow a stdlib name at this layer (the
merge order below ensures it) — same protection `true`/`false`/`nil` already
have inside `Zak.Interpreter` itself, just one level up. A *script* can
still shadow `Math`/`Array` locally with its own `let`, same as any other
global; this only stops a native-Elm-code caller from redefining what
`Math`/`Array` mean for every script it runs.
-}

import Dict exposing (Dict)
import Zak.Array as Array
import Zak.Interpreter as Interpreter exposing (Error, NativeValue, Value)
import Zak.Math as Math


{-| `gameNatives` merged with the full stdlib, stdlib winning any name
collision (`Dict.union` prefers its first argument's keys).
-}
natives : Dict String NativeValue -> Dict String NativeValue
natives gameNatives =
    Dict.union (Dict.union Math.natives Array.natives) gameNatives


run : Dict String NativeValue -> String -> Result Error Value
run gameNatives source =
    Interpreter.run (natives gameNatives) source


runExpr : Dict String NativeValue -> String -> Result Error Value
runExpr gameNatives source =
    Interpreter.runExpr (natives gameNatives) source
