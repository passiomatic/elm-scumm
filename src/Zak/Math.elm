module Zak.Math exposing (natives)

{-| Native math functions Zak genuinely cannot express on its own —
trigonometry, wrapping Elm's own `Basics` implementations directly.
Contrast with `Zak.Prelude`: something like `abs` belongs there instead,
since it's fully expressible from Zak's own operators/control-flow: there's
no way to compute a sine or cosine that way, so these have to be native.

Exposes `natives`, a fragment of the `Dict String Value` meant to be merged
with any other native-providing module before being passed to
`Zak.Interpreter.run`/`runExpr`.
-}

import Dict exposing (Dict)
import Zak.Interpreter exposing (RuntimeError(..), Value(..))


natives : Dict String Value
natives =
    Dict.fromList
        [ ( "cos", unaryNumber cos )
        , ( "sin", unaryNumber sin )
        , ( "tan", unaryNumber tan )
        , ( "acos", unaryNumber acos )
        , ( "asin", unaryNumber asin )
        , ( "atan", unaryNumber atan )
        , ( "atan2", binaryNumber atan2 )
        ]


{-| Wraps a plain `Float -> Float` Elm function as a one-argument Zak
native: checks arity and argument type, then calls straight through.
-}
unaryNumber : (Float -> Float) -> Value
unaryNumber f =
    VNative
        (\args ->
            case args of
                [ VNumber n ] ->
                    Ok (VNumber (f n))

                [ other ] ->
                    Err (TypeError { expected = "Number", got = other })

                _ ->
                    Err (WrongArgCount { expected = 1, got = List.length args })
        )


{-| Same as `unaryNumber`, for a two-argument `Float -> Float -> Float`
function like `atan2`. Checks the first argument's type before the
second's, matching `Zak.Interpreter`'s own `numberOp` convention.
-}
binaryNumber : (Float -> Float -> Float) -> Value
binaryNumber f =
    VNative
        (\args ->
            case args of
                [ VNumber a, VNumber b ] ->
                    Ok (VNumber (f a b))

                [ VNumber _, other ] ->
                    Err (TypeError { expected = "Number", got = other })

                [ other, _ ] ->
                    Err (TypeError { expected = "Number", got = other })

                _ ->
                    Err (WrongArgCount { expected = 2, got = List.length args })
        )
