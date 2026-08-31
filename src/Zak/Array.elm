module Zak.Array exposing (natives)

{-| `Array` functions under one namespace record (`Array.length(a)`,
`Array.get(0, a)`, ...), following the exact same shape as `Zak.Math`:
`natives` is a fragment of the `Dict String NativeValue` meant to be merged
with any other native-providing module before being passed to
`Zak.Interpreter.run`/`runExpr`. `Array` is core enough that most callers
will always want it, but it's still supplied this way rather than baked
into the interpreter unconditionally — `Zak.Interpreter`'s own module doc
is explicit that it's "game-agnostic by design... everything else is
supplied by the caller as native functions", and an exception for `Array`
specifically would also force these functions to live inside
`Zak.Interpreter` itself, since seeding a namespace unconditionally from
`initialState` while its functions lived in a separate module (needing to
import `Zak.Interpreter` back) would be a circular import.

Per `design/Dinky Findings.md`'s "Core v1", this is deliberately a small,
evidence-backed starting set — `length`, `empty?`, `get`, `set` (pure),
`set!` (in-place), `member?` — not the full Elm+Squirrel union worked out
in that draft; the rest stays backlog until a script actually needs the
next function.

Unlike `Zak.Math`'s natives, these genuinely need `State` (not just thread
it through unchanged): every one of them has to read `arrayHeap` to get at
a `VArray`'s actual contents, and `set`/`set!` need to allocate or mutate a
cell there too.
-}

import Array exposing (Array)
import Dict exposing (Dict)
import Zak.Interpreter
    exposing
        ( NativeValue(..)
        , RuntimeError(..)
        , State
        , Value(..)
        , allocArrayCell
        , valuesEqual
        )


natives : Dict String NativeValue
natives =
    Dict.singleton "Array"
        (NativeNamespace
            (Dict.fromList
                [ ( "length", NativeFunction arrayLength )
                , ( "empty?", NativeFunction arrayEmpty )
                , ( "get", NativeFunction arrayGet )
                , ( "set", NativeFunction arraySet )
                , ( "set!", NativeFunction arraySetMut )
                , ( "member?", NativeFunction arrayMember )
                ]
            )
        )


{-| Looks up a `VArray`'s actual contents in `state.arrayHeap`. The
`Nothing` case (an id with no entry) can't happen for any `VArray` the
interpreter itself ever produces — ids only ever come from
`allocArrayCell` — so it's treated as an empty array rather than threading
a new error case through every caller for something that would be an
interpreter bug, not a runtime condition a script could trigger.
-}
arrayContents : State -> Int -> Array Value
arrayContents state id =
    Dict.get id state.arrayHeap |> Maybe.withDefault Array.empty


{-| Converts a Zak `Number` (always a `Float`, per the language's design) to
the `Int` an actual array index needs. Rounds rather than rejecting a
fractional index outright — nobody would deliberately write
`Array.get(2.5, arr)`, so this favors not inventing a new error case for a
degenerate input over silently doing nothing useful with it.
-}
arrayIndex : Float -> Int
arrayIndex indexFloat =
    round indexFloat


arrayLength : State -> List Value -> Result RuntimeError ( Value, State )
arrayLength state args =
    case args of
        [ VArray id ] ->
            Ok ( VNumber (toFloat (Array.length (arrayContents state id))), state )

        [ other ] ->
            Err (TypeError { expected = "Array", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


arrayEmpty : State -> List Value -> Result RuntimeError ( Value, State )
arrayEmpty state args =
    case args of
        [ VArray id ] ->
            Ok ( VBool (Array.isEmpty (arrayContents state id)), state )

        [ other ] ->
            Err (TypeError { expected = "Array", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Array.get(index, array)` — per `design/Dinky Findings.md`'s resolved
out-of-bounds semantics, an `index` outside `0 <= index < length` is a
runtime error (matching Squirrel exactly), not `Nil` — deliberately not
the `Maybe`-style convention this draft uses elsewhere for genuine
"might not be there" queries.
-}
arrayGet : State -> List Value -> Result RuntimeError ( Value, State )
arrayGet state args =
    case args of
        [ VNumber indexFloat, VArray id ] ->
            let
                contents =
                    arrayContents state id
            in
            case Array.get (arrayIndex indexFloat) contents of
                Just value ->
                    Ok ( value, state )

                Nothing ->
                    Err (IndexOutOfBounds { index = indexFloat, length = Array.length contents })

        [ VNumber _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Array.set(index, value, array)` — pure, returns a new array; same
out-of-bounds error as `Array.get`, and (per the same resolved discussion)
deliberately does *not* follow Elm's own `Array.set`, which silently
leaves an out-of-range array unaltered instead of erroring.
-}
arraySet : State -> List Value -> Result RuntimeError ( Value, State )
arraySet state args =
    case args of
        [ VNumber indexFloat, value, VArray id ] ->
            let
                contents =
                    arrayContents state id

                index =
                    arrayIndex indexFloat
            in
            if index >= 0 && index < Array.length contents then
                let
                    ( newId, state1 ) =
                        allocArrayCell state (Array.set index value contents)
                in
                Ok ( VArray newId, state1 )

            else
                Err (IndexOutOfBounds { index = indexFloat, length = Array.length contents })

        [ VNumber _, _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        [ other, _, _ ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Array.set!(index, value, array)` — the in-place counterpart to
`Array.set`: same argument shape and the same out-of-bounds error, but
overwrites the *existing* array cell instead of allocating a new one, and
returns the array itself (same id) rather than a fresh `VArray` — the one
function in this initial set that actually needs `Array` to be
heap-backed, since this is only "in place" if every other `Value` holding
this same id observes the change too.
-}
arraySetMut : State -> List Value -> Result RuntimeError ( Value, State )
arraySetMut state args =
    case args of
        [ VNumber indexFloat, value, VArray id ] ->
            let
                contents =
                    arrayContents state id

                index =
                    arrayIndex indexFloat
            in
            if index >= 0 && index < Array.length contents then
                let
                    state1 =
                        { state | arrayHeap = Dict.insert id (Array.set index value contents) state.arrayHeap }
                in
                Ok ( VArray id, state1 )

            else
                Err (IndexOutOfBounds { index = indexFloat, length = Array.length contents })

        [ VNumber _, _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        [ other, _, _ ] ->
            Err (TypeError { expected = "Number", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


arrayMember : State -> List Value -> Result RuntimeError ( Value, State )
arrayMember state args =
    case args of
        [ value, VArray id ] ->
            Ok ( VBool (arrayContents state id |> Array.toList |> List.any (valuesEqual value)), state )

        [ _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })
