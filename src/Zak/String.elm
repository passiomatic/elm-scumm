module Zak.String exposing (natives)

{-| String-related functions under one `String` namespace table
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
identity to mutate in the first place (unlike `VArray`/`VTable`, which
are heap cells precisely so they *can* be mutated in place and shared —
see `Zak.Runtime`'s own `Value` doc). "A targeted edit mutates, a
whole-collection derivation doesn't" (see "Arrays" in the language
reference) is a real choice for `Array`/`Table`; for `String` there's no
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

Deliberately *not* recursive for `Array`/`Table`: a Zak array or table
can hold a reference to itself (`Array.push(a, a)`), so field-by-field
printing risks looping forever on a cycle. Solving that safely is a real,
separate problem — for now these get a fixed placeholder rather than
attempting to print their contents.

Exposes `natives`, merged in automatically by `Zak.Interpreter` (along
with `Zak.Math`/`Zak.Debug`/`Zak.Globals`) for `run`/`initialWorld`/
`runIncremental` — nothing needs to import or merge this by hand.
`runExpr` is the one entry point that deliberately does *not* include it.
-}

import Array
import Dict exposing (Dict)
import Hex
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
                , ( "format", NativeFunction stringFormat )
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


{-| `String.replace(string, needle, replacement)` — the subject first,
matching `String.append`/`String.format`'s own argument order (and real
precedent: Lua's `string.gsub(s, pattern, repl)` puts its subject first
too, confirmed directly). Not the target-last order this used to have —
that was borrowed from `Array.get_default`/`Table.get_default`, back
when `Array`/`Table` themselves put their own target last; now that
they've moved to target-first (see "Arrays"/"Tables" in the language
reference for the fuller history), keeping `replace` target-last would
have made it the one `String` function that disagreed with its own
siblings, for no reason tied to `String` itself. Wraps Elm's
`String.replace` directly — literal substring replacement, no regex,
replacing every occurrence, not just the first.

Deliberately reuses Elm's behavior verbatim on an empty `needle`, rather
than special-casing it into an error: `String.replace("abc", "", "-")`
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
        [ VString string, VString needle, VString replacement ] ->
            Ok ( VString (String.replace needle replacement string), state )

        [ other, VString _, VString _ ] ->
            Err (TypeError { expected = "String", got = other })

        [ _, VString _, other ] ->
            Err (TypeError { expected = "String", got = other })

        [ _, other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `String.append(a, b)` — literally `a ++ b`: Zak's own `++` is already
String-only (unlike Elm's polymorphic `(++)`), so this needs no
type-widening, just a callable spelling of the same operation. The one
thing `++` genuinely can't do that this can: Zak operators are
grammar-level, never reified as a callable `Value` — there's no way to
write `Array.foldr(strings, ++, "")`, since `++` isn't an expression on
its own — so `String.append` is the only way to hand
string-concatenation to something like `Array.foldr` as a first-class
function argument, the same reason `Table.get`/`Array.get` exist
alongside `.field`/`[index]` syntax rather than only duplicating it.
Note it composes with `Array.foldr`, not `Array.foldl`: `foldl`'s
callback convention is `fn(element, accumulator)`, so
`Array.foldl(["a","b","c"], String.append, "")` gives `"cba"`, not
`"abc"` — only `Array.foldr(["a","b","c"], String.append, "")` gives the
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


{-| `String.format(format, args)` — substitutes each `%s`/`%d`/`%f`/`%x`/
`%X`/`%%` in `format`, in order, with values from `args` (an `Array`).
Checked directly against Lua's own manual, Squirrel's real
`sqstdstring.cpp` source, and Python's own docs before deciding what to
leave out, not just what to include — see `design/Zak Built-in
Functions.md`'s own "String.format" section for the full rationale (all
three references ship a much larger `printf`-derived mini-language; this
is a deliberately small slice of it: no flags/width/precision, nothing
beyond these five directives).

`%x`/`%X` (lowercase/uppercase hex) truncate toward zero like `%d`, then
format via `Hex.toString` (`rtfeldman/elm-hex`). One deliberate divergence
from Squirrel/Lua's own `%x`, confirmed directly (`format("%x", -1)` in
real Squirrel prints the 64-bit two's-complement bit pattern, all `f`s):
Zak's `Number` has no fixed integer width anywhere else in the language,
so there's no principled width to wrap a negative value around — `%x`/`%X`
sign-prefix instead (`String.format("%x", [-255]) == "-ff"`), exactly
matching `Hex.toString`'s own behavior, not inventing a new rule.

`args` is never optional — always exactly two arguments, even when
`format` has no placeholders at all (`String.format("100%%", [])`, not
`String.format("100%%")`) — this native's own arity is exact, matching
every other `NativeFunction` in the language (Zak's real default-argument
mechanism, `function(a, b=1): ... end`, only applies to `function(...)`
closures, not natives — see `Engine.Actor.playAnimation`'s own doc for a
native that opts into the same *calling convention* anyway, via Elm-side
arity handling rather than Zak-level defaults).

Its own length must equal the number of `%s`/`%d`/`%f` placeholders in
`format` **exactly** — checked once, up front, against `countPlaceholders`
below, before any actual substitution happens, so a mismatch always
reports the true placeholder count and the true argument count, not
wherever the walk over `format` happened to run out first. Both too few
and too many are `FormatArgMismatch`, never silently tolerated (Lua/
Squirrel silently drop unused extra arguments; Python errors, and that's
the one Zak follows here, matching every other arity/bounds mismatch in
the language).

`%s` accepts any value at all (the same `displayString` `String.from`
itself uses); `%d`/`%f` are hard `TypeError`s on anything but a `Number`.
`%d` truncates a fractional value toward zero (Elm's own `truncate`
already does exactly this — confirmed this is what Lua, Squirrel, *and*
Python's real `%d` all do too, not assumed from C habit); `%f` keeps the
full value via the same `String.fromFloat`-based path `displayString`'s
own `Number` case already uses (no fixed decimal-place count yet — that's
what precision support would add, once it's ever needed).
-}
stringFormat : State -> List Value -> Result RuntimeError ( Value, State )
stringFormat state args =
    case args of
        [ VString format, VArray arrayId ] ->
            let
                argValues =
                    Array.toList (Dict.get arrayId state.arrayHeap |> Maybe.withDefault Array.empty)

                expectedCount =
                    countPlaceholders (String.toList format)

                actualCount =
                    List.length argValues
            in
            if expectedCount /= actualCount then
                Err (FormatArgMismatch { expected = expectedCount, got = actualCount })

            else
                substituteFormat (String.toList format) argValues
                    |> Result.map (\formatted -> ( VString formatted, state ))

        [ VString _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| How many of `%s`/`%d`/`%f`/`%x`/`%X` appear in `format` — `%%` and an
unknown directive both consume no argument, so neither counts here; an
unknown directive is left for `substituteFormat` to actually report as
`UnknownFormatDirective`, once the (unrelated) argument-count check this
feeds has already passed.
-}
countPlaceholders : List Char -> Int
countPlaceholders chars =
    case chars of
        [] ->
            0

        '%' :: '%' :: rest ->
            countPlaceholders rest

        '%' :: 's' :: rest ->
            1 + countPlaceholders rest

        '%' :: 'd' :: rest ->
            1 + countPlaceholders rest

        '%' :: 'f' :: rest ->
            1 + countPlaceholders rest

        '%' :: 'x' :: rest ->
            1 + countPlaceholders rest

        '%' :: 'X' :: rest ->
            1 + countPlaceholders rest

        '%' :: _ :: rest ->
            countPlaceholders rest

        _ :: rest ->
            countPlaceholders rest


{-| Walks `format` once, consuming one of `args` per `%s`/`%d`/`%f` in the
order each appears. Only ever called after `stringFormat` has already
confirmed `args`' length matches `countPlaceholders format` exactly, so
every `[]` branch below (a placeholder found with no argument left to
consume) is structurally unreachable — `Debug.todo`, not a fabricated
`RuntimeError`, the same "assert, don't invent a fake recoverable value"
convention `Zak.Interpreter`'s own `signalValue` already uses for its
equally-impossible cases.
-}
substituteFormat : List Char -> List Value -> Result RuntimeError String
substituteFormat chars args =
    case chars of
        [] ->
            Ok ""

        '%' :: '%' :: rest ->
            substituteFormat rest args |> Result.map (\s -> "%" ++ s)

        '%' :: 's' :: rest ->
            case args of
                value :: restArgs ->
                    substituteFormat rest restArgs |> Result.map (\s -> displayString value ++ s)

                [] ->
                    Debug.todo "String.format: %s with no argument left -- arg count was already checked"

        '%' :: 'd' :: rest ->
            case args of
                (VNumber n) :: restArgs ->
                    substituteFormat rest restArgs |> Result.map (\s -> String.fromInt (truncate n) ++ s)

                other :: _ ->
                    Err (TypeError { expected = "Number", got = other })

                [] ->
                    Debug.todo "String.format: %d with no argument left -- arg count was already checked"

        '%' :: 'f' :: rest ->
            case args of
                (VNumber n) :: restArgs ->
                    substituteFormat rest restArgs |> Result.map (\s -> String.fromFloat n ++ s)

                other :: _ ->
                    Err (TypeError { expected = "Number", got = other })

                [] ->
                    Debug.todo "String.format: %f with no argument left -- arg count was already checked"

        '%' :: 'x' :: rest ->
            case args of
                (VNumber n) :: restArgs ->
                    substituteFormat rest restArgs |> Result.map (\s -> Hex.toString (truncate n) ++ s)

                other :: _ ->
                    Err (TypeError { expected = "Number", got = other })

                [] ->
                    Debug.todo "String.format: %x with no argument left -- arg count was already checked"

        '%' :: 'X' :: rest ->
            case args of
                (VNumber n) :: restArgs ->
                    substituteFormat rest restArgs |> Result.map (\s -> String.toUpper (Hex.toString (truncate n)) ++ s)

                other :: _ ->
                    Err (TypeError { expected = "Number", got = other })

                [] ->
                    Debug.todo "String.format: %X with no argument left -- arg count was already checked"

        '%' :: directive :: _ ->
            Err (UnknownFormatDirective ("%" ++ String.fromChar directive))

        [ '%' ] ->
            Err (UnknownFormatDirective "%")

        c :: rest ->
            substituteFormat rest args |> Result.map (\s -> String.fromChar c ++ s)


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

        VTable _ ->
            "<table>"

        VFunction _ _ _ ->
            "<function>"

        VNative _ ->
            "<function>"

        VNativeThread _ ->
            "<function>"
