module Zak.Prelude exposing (source)

{-| Zak source for standard-library functions that are fully expressible in
Zak itself — no native/Elm implementation needed. `Zak.Interpreter` parses
and runs this once into the global scope before every program/expression it
evaluates, so every script sees these names already bound, the same way
`true`/`false`/`nil` are.

A function defined here gets full arity checking (via ordinary function-call
semantics — the same mechanism any user-defined function gets) and type
checking (via whatever operators its body happens to use) for free, with no
bespoke validation code required the way a native needs.

Add a function here whenever it's expressible purely from existing
operators/control-flow (`abs`, `min`, `max`, `clamp`, ...). Reach for a
native only when it genuinely isn't — irrational/transcendental math
(`sqrt`, `sin`/`cos`), randomness, or anything touching the game engine.
-}


source : String
source =
    """
let abs = function(n):
    if n < 0:
        return -n
    end
    return n
end
"""
