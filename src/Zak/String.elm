module Zak.String exposing (natives)

{-| String-related functions under one `String` namespace record
(`String.from(value)`, `String.length(string)`, ...), following the exact
same shape as `Zak.Math`. `from` was this namespace's seed; `length`,
`empty?`, `reverse`, `replace`, and `append` are its first real
*manipulation* functions — Zak's counterparts to Elm's own
`String.length`/`isEmpty`/`reverse`/`replace`/`append` — added the moment
a script actually needed them, per "a small, evidence-backed core,
extended later" (the same philosophy `Zak.Array`'s own build-out already
followed). More will likely land here the same way as further needs
surface.

Every function in this namespace is pure, with no exception and no `!`
twin for any of them — not a per-function naming choice, but because a
`VString` wraps a plain Elm `String` directly, with no heap id and so no
identity to mutate in the first place (unlike `VArray`/`VRecord`, which
are heap cells precisely so they *can* be mutated in place and shared —
see `Zak.Runtime`'s own `Value` doc). "A targeted edit mutates, a
whole-collection derivation doesn't" (see "Arrays" in the language
reference) is a real choice for `Array`/`Record`; for `String` there's no
mutating option to choose between, so the question never arises.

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
                , ( "length", NativeFunction stringLength )
                , ( "empty?", NativeFunction stringEmpty )
                , ( "reverse", NativeFunction stringReverse )
                , ( "replace", NativeFunction stringReplace )
                , ( "append", NativeFunction stringAppend )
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


{-| `String.length(string)` — Elm's own `String.length` directly, which
counts UTF-16 code units, not user-perceived characters: an astral-plane
character (most emoji) is stored as a surrogate pair and counts as 2,
not 1 — inherited rather than adjusted for, the same way `Math.round`
inherits Elm's own round-half-up tie-breaking rather than reimplementing
rounding some other way.
-}
stringLength : State -> List Value -> Result RuntimeError ( Value, State )
stringLength state args =
    case args of
        [ VString string ] ->
            Ok ( VNumber (toFloat (String.length string)), state )

        [ other ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `String.empty?(string)` — the `String` counterpart to `Array.empty?`,
same naming (no `is_`/`has_` prefix) and same shape: a plain predicate,
no way for this to fail beyond a wrong type or wrong arg count.
-}
stringEmpty : State -> List Value -> Result RuntimeError ( Value, State )
stringEmpty state args =
    case args of
        [ VString string ] ->
            Ok ( VBool (String.isEmpty string), state )

        [ other ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `String.reverse(string)` — Elm's own `String.reverse` directly:
always pure, since `String` has no identity to mutate in the first
place, so there was never a mutating form to choose between here (see
"Arrays" in the language reference for the rule this sidesteps).
Confirmed straight from `Elm.Kernel.String`'s own implementation:
surrogate-pair aware (an astral-plane character, most emoji included,
reverses as one whole unit, not two swapped halves), but not
grapheme-cluster aware — a base character followed by a separate
combining-diacritic code point would still come back scrambled. Worth
knowing, not worth blocking on: no grapheme-cluster support exists
anywhere else in Zak either.
-}
stringReverse : State -> List Value -> Result RuntimeError ( Value, State )
stringReverse state args =
    case args of
        [ VString string ] ->
            Ok ( VString (String.reverse string), state )

        [ other ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `String.replace(needle, replacement, string)` — argument order
matches `Array.get_default(index, default, array)`/
`Record.get_default(name, default, record)`: operands first, the value
being operated on last. Elm's own `String.replace before after string`
already puts its subject last, so this needed no reordering, just a
rename (`needle`/`replacement` read clearer than `before`/`after` for
what these actually are). Wraps Elm's `String.replace` directly —
literal substring replacement, no regex, replacing every occurrence,
not just the first.

Deliberately reuses Elm's behavior verbatim on an empty `needle`, rather
than special-casing it into an error: `String.replace("", "-", "abc")`
returns `"a-b-c"`, inserting `replacement` between every character
(Elm's own `join after (split before string)`, and JS's
`"abc".split("")` underneath that, is where this comes from). Surprising
on first read, but not corrupted or undefined the way a zero divisor or
an empty-array `pop` are — `""` is a perfectly ordinary `String` value
with a real, if unusual, meaning here. Stays in the same bucket as
`Math.round`'s tie-breaking or `Array.range`'s `lo > hi` case: a real,
deterministic Elm behavior, inherited and documented rather than
guarded against.
-}
stringReplace : State -> List Value -> Result RuntimeError ( Value, State )
stringReplace state args =
    case args of
        [ VString needle, VString replacement, VString string ] ->
            Ok ( VString (String.replace needle replacement string), state )

        [ VString _, VString _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ VString _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        [ other, _, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `String.append(a, b)` — literally `a ++ b`: Zak's own `++` is already
String-only (unlike Elm's polymorphic `(++)`), so this needs no
type-widening, just a callable spelling of the same operation. The one
thing `++` genuinely can't do that this can: Zak operators are
grammar-level, never reified as a callable `Value` — there's no way to
write `Array.foldr(++, "", strings)`, since `++` isn't an expression on
its own — so `String.append` is the only way to hand
string-concatenation to something like `Array.foldr` as a first-class
function argument, the same reason `Record.get`/`Array.get` exist
alongside `.field`/`[index]` syntax rather than only duplicating it.
Note it composes with `Array.foldr`, not `Array.foldl`: `foldl`'s
callback convention is `fn(element, accumulator)`, so
`Array.foldl(String.append, "", ["a","b","c"])` gives `"cba"`, not
`"abc"` — only `Array.foldr(String.append, "", ["a","b","c"])` gives the
expected `"abc"`.
-}
stringAppend : State -> List Value -> Result RuntimeError ( Value, State )
stringAppend state args =
    case args of
        [ VString a, VString b ] ->
            Ok ( VString (a ++ b), state )

        [ VString _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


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

        VNativeThread _ ->
            "<function>"
