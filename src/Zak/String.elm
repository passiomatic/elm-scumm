module Zak.String exposing (natives)

{-| String-related functions under one `String` namespace record
(`String.from(value)`, ...), following the exact same shape as `Zak.Math`.
`from` is the seed of this namespace, not the whole of it — real string
*manipulation* (length, slice, split, contains, ...) will land here too as
scripts actually need it, per "a small, evidence-backed core, extended
later" (the same philosophy `Zak.Array`'s own build-out already followed).
None of that exists yet, so this module is deliberately just one function
today.

`String.from(value)` exists because `++` (string concatenation) is
deliberately strict — both sides must already be a `String`, no
coercion, matching every other operator/native in the language (`Math`
functions, `Array.get`'s bounds check, `print` itself) — so building a
message out of literal text and a computed value needs an explicit
conversion step: `"I have " ++ String.from(shots) ++ " shots left"`.

Unlike `print`, this needs no `Debug.*` stand-in and no side-effect
channel at all — converting a `Value` to a `String` is pure, so it's
implemented as a plain, permanent, hand-written formatter, safe under
`elm make --optimize`.

Deliberately *not* recursive for `Array`/`Record`: a Zak array or record
can hold a reference to itself (`Array.push(a, a)`), so field-by-field
printing risks looping forever on a cycle. Solving that safely is a real,
separate problem — for now these get a fixed placeholder rather than
attempting to print their contents.

Exposes `natives`, merged in automatically by `Zak.Interpreter` (along
with `Zak.Math`/`Zak.Globals`) for `run`/`initialWorld`/`runIncremental` —
nothing needs to import or merge this by hand. `runExpr` is the one entry
point that deliberately does *not* include it.
-}

import Dict exposing (Dict)
import Zak.Runtime exposing (NativeValue(..), RuntimeError(..), State, Value(..))


natives : Dict String NativeValue
natives =
    Dict.singleton "String"
        (NativeNamespace
            (Dict.fromList
                [ ( "from", NativeFunction stringFrom )
                ]
            )
        )


{-| Accepts any `Value` at all — there's a display string for every case,
so the only possible error is calling it with the wrong number of
arguments.
-}
stringFrom : State -> List Value -> Result RuntimeError ( Value, State )
stringFrom state args =
    case args of
        [ value ] ->
            Ok ( VString (displayString value), state )

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


displayString : Value -> String
displayString value =
    case value of
        VString s ->
            s

        VNumber n ->
            String.fromFloat n

        VBool True ->
            "true"

        VBool False ->
            "false"

        VNil ->
            "nil"

        VArray _ ->
            "<array>"

        VRecord _ ->
            "<record>"

        VFunction _ _ _ ->
            "<function>"

        VNative _ ->
            "<function>"
