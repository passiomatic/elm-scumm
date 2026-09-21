module Zak.Math exposing (natives)

{-| Math functions under one `Math` namespace table (`Math.cos(1)`,
`Math.abs(-1)`, ...) rather than flooding the global scope with each name.
Most of these (trigonometry) genuinely need native code — there's no way
to compute a sine or cosine from Zak's own operators — so they're plain
`NativeFunction`s wrapping Elm's own `Basics` implementations directly.
`abs`, though, *is* fully expressible from Zak's own operators/control-flow,
so it's written as Zak source (`NativeZakExpr`) instead of native code —
"don't implement what the language can already express" applies here too,
it just happens to sit inside a namespace instead of the global scope.

Building `abs` this way, as part of the same `Math` `NativeNamespace` as
the native trig functions, is also what avoids ever needing to add an
`abs` field to an already-built `Math` table after the fact (which the
language disallows) — the whole namespace, native and Zak-defined members
alike, is built in one atomic step.

`Math.pi` is a `NativeConstant` — a plain value, not something callable,
wrapping Elm's own `Basics.pi` directly (same idea as `abs`/the trig
functions: reuse what Elm already gives you rather than hand-typing a
`3.14159...` literal into Zak source and hoping it's precise enough).

`Math.round` wraps Elm's own `Basics.round` (converted back to `Float`,
since Zak has no separate integer type). Worth knowing: Elm's `round`
breaks ties by always rounding *up* (toward positive infinity) — `round
1.5 == 2` but `round -1.5 == -1`, not `-2` — rather than the more common
"round half away from zero" most people expect. `Math.round` inherits
this exact behavior rather than reimplementing rounding some other way.

Exposes `natives`, a single `"Math"` namespace entry — a fragment of the
`Dict String NativeValue` `Zak.Interpreter` merges in automatically (along
with `Zak.String`/`Zak.Debug`/`Zak.Globals`) for `run`/`initialWorld`/
`runIncremental`. Nothing needs to import or merge this by hand —
`runExpr` is the one entry point that deliberately does *not* include it
(see `Zak.Interpreter`'s own module doc for why).
-}

import Dict exposing (Dict)
import Zak.Runtime exposing (NativeValue(..), RuntimeError(..), State, Value(..))


natives : Dict String NativeValue
natives =
    Dict.singleton "Math"
        (NativeNamespace
            (Dict.fromList
                [ ( "pi", NativeConstant (VNumber pi) )
                , ( "cos", NativeFunction (unaryNumber cos) )
                , ( "sin", NativeFunction (unaryNumber sin) )
                , ( "tan", NativeFunction (unaryNumber tan) )
                , ( "acos", NativeFunction (unaryNumber acos) )
                , ( "asin", NativeFunction (unaryNumber asin) )
                , ( "atan", NativeFunction (unaryNumber atan) )
                , ( "atan2", NativeFunction (binaryNumber atan2) )
                , ( "round", NativeFunction (unaryNumber (\n -> toFloat (round n))) )
                , ( "sqrt", NativeFunction (unaryNumber sqrt) )
                , ( "abs"
                  , NativeZakExpr
                        """
                        function(n):
                            if n < 0:
                                return -n
                            end
                            return n
                        end
                        """
                  )
                ]
            )
        )


{-| Wraps a plain `Float -> Float` Elm function as a one-argument Zak
native: checks arity and argument type, then calls straight through. Takes
(and passes through unchanged) the `State` every `NativeFunction` now
threads — Math's own functions never touch the heap, but the signature is
shared with natives that do (see `Zak.Interpreter`'s `Array.*`).
-}
unaryNumber : (Float -> Float) -> (State -> List Value -> Result RuntimeError ( Value, State ))
unaryNumber f state args =
    case args of
        [ VNumber n ] ->
            Ok ( VNumber (f n), state )

        [ other ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| Same as `unaryNumber`, for a two-argument `Float -> Float -> Float`
function like `atan2`. Checks the first argument's type before the
second's, matching `Zak.Interpreter`'s own `numberOp` convention.
-}
binaryNumber : (Float -> Float -> Float) -> (State -> List Value -> Result RuntimeError ( Value, State ))
binaryNumber f state args =
    case args of
        [ VNumber a, VNumber b ] ->
            Ok ( VNumber (f a b), state )

        [ VNumber _, other ] ->
            Err (TypeError { expected = "Number", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })
