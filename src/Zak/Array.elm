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

Per `design/Zak Built-in Functions.md`'s "Array" section, this is a small,
evidence-backed set sourced from Elm's own real `Array` module (not
Squirrel's larger, duplicate-name-heavy one, and not Elm's `List`):
`length`, `empty?`, `get`, `set`, `push`, `member?`, `map`, `indexed_map`,
`filter`, `foldl`, `foldr`. Every function that mutates (`set`, `push`)
always mutates — there's no separate copy-returning sibling and no `!`
suffix, since a mutating collection function here is never one of a pure/
mutating pair to disambiguate from (see the language reference's
"Arrays" and "Identifiers and reserved words" for the full rule and its
Ruby precedent). `Array.remove`/`remove_value` was considered and
deliberately deferred, not added: real precedent disagrees on whether it
should remove one matching value (Squirrel/Dinky's `arrayfindremove`) or
every matching value (Ruby's `delete`).

Unlike `Zak.Math`'s natives, these genuinely need `State` (not just thread
it through unchanged): every one of them has to read `arrayHeap` to get at
a `VArray`'s actual contents, `set`/`push` mutate a cell there, and
`map`/`indexed_map`/`filter` allocate a new one. `map`/`indexed_map`/
`filter`/`foldl`/`foldr` additionally need `callFunction`, since each
calls back into a Zak function value (the `fn`/`predicate` argument) once
per element.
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
        , callFunction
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
                , ( "push", NativeFunction arrayPush )
                , ( "member?", NativeFunction arrayMember )
                , ( "map", NativeFunction arrayMap )
                , ( "indexed_map", NativeFunction arrayIndexedMap )
                , ( "filter", NativeFunction arrayFilter )
                , ( "foldl", NativeFunction arrayFoldl )
                , ( "foldr", NativeFunction arrayFoldr )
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


{-| `Array.set(index, value, array)` — a targeted edit, per
`design/Zak Language Reference.md`'s "Arrays": always mutates `array`
directly and returns the array itself (same id), never a copy — there's no
separate pure sibling and no `!` suffix (see that section, and
"Identifiers and reserved words", for why). Same out-of-bounds error as
`Array.get`, and deliberately does *not* follow Elm's own `Array.set`,
which silently leaves an out-of-range array unaltered instead of erroring.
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


{-| `Array.push(value, array)` — a targeted edit, same as `Array.set`:
always mutates `array` directly, growing it by one, and returns the array
itself. No bounds to check — appending is always valid, unlike `set`.
-}
arrayPush : State -> List Value -> Result RuntimeError ( Value, State )
arrayPush state args =
    case args of
        [ value, VArray id ] ->
            let
                state1 =
                    { state | arrayHeap = Dict.insert id (Array.push value (arrayContents state id)) state.arrayHeap }
            in
            Ok ( VArray id, state1 )

        [ _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


arrayMember : State -> List Value -> Result RuntimeError ( Value, State )
arrayMember state args =
    case args of
        [ value, VArray id ] ->
            Ok ( VBool (arrayContents state id |> Array.toList |> List.any (valuesEqual value)), state )

        [ _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| `Array.map(fn, array)` — a whole-collection derivation: never mutates
`array`, always allocates and returns a new one, same length. Calls `fn`
once per element, threading `State` through since `fn` may itself touch
the heap (e.g. it could allocate more arrays/records of its own).
-}
arrayMap : State -> List Value -> Result RuntimeError ( Value, State )
arrayMap state args =
    case args of
        [ fn, VArray id ] ->
            mapValues state fn (Array.toList (arrayContents state id))
                |> Result.map
                    (\( mapped, state1 ) ->
                        let
                            ( newId, state2 ) =
                                allocArrayCell state1 (Array.fromList mapped)
                        in
                        ( VArray newId, state2 )
                    )

        [ _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


mapValues : State -> Value -> List Value -> Result RuntimeError ( List Value, State )
mapValues state fn values =
    case values of
        [] ->
            Ok ( [], state )

        first :: rest ->
            callFunction state fn [ first ]
                |> Result.andThen
                    (\( mappedFirst, state1 ) ->
                        mapValues state1 fn rest
                            |> Result.map (\( mappedRest, state2 ) -> ( mappedFirst :: mappedRest, state2 ))
                    )


{-| `Array.indexed_map(fn, array)` — like `Array.map`, but `fn` also
receives each element's index (`fn(index, element)`), matching Elm's
`indexedMap` signature order.
-}
arrayIndexedMap : State -> List Value -> Result RuntimeError ( Value, State )
arrayIndexedMap state args =
    case args of
        [ fn, VArray id ] ->
            indexedMapValues state fn (Array.toIndexedList (arrayContents state id))
                |> Result.map
                    (\( mapped, state1 ) ->
                        let
                            ( newId, state2 ) =
                                allocArrayCell state1 (Array.fromList mapped)
                        in
                        ( VArray newId, state2 )
                    )

        [ _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


indexedMapValues : State -> Value -> List ( Int, Value ) -> Result RuntimeError ( List Value, State )
indexedMapValues state fn indexedValues =
    case indexedValues of
        [] ->
            Ok ( [], state )

        ( index, value ) :: rest ->
            callFunction state fn [ VNumber (toFloat index), value ]
                |> Result.andThen
                    (\( mappedFirst, state1 ) ->
                        indexedMapValues state1 fn rest
                            |> Result.map (\( mappedRest, state2 ) -> ( mappedFirst :: mappedRest, state2 ))
                    )


{-| `Array.filter(predicate, array)` — a whole-collection derivation: never
mutates `array`, always allocates and returns a new one holding only the
elements `predicate` returned `true` for. `predicate` must return a `Bool`,
same as any other Boolean-position value in the language (see the `if`/
`while` condition rule in the language reference).
-}
arrayFilter : State -> List Value -> Result RuntimeError ( Value, State )
arrayFilter state args =
    case args of
        [ predicate, VArray id ] ->
            filterValues state predicate (Array.toList (arrayContents state id))
                |> Result.map
                    (\( filtered, state1 ) ->
                        let
                            ( newId, state2 ) =
                                allocArrayCell state1 (Array.fromList filtered)
                        in
                        ( VArray newId, state2 )
                    )

        [ _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


filterValues : State -> Value -> List Value -> Result RuntimeError ( List Value, State )
filterValues state predicate values =
    case values of
        [] ->
            Ok ( [], state )

        first :: rest ->
            callFunction state predicate [ first ]
                |> Result.andThen
                    (\( kept, state1 ) ->
                        case kept of
                            VBool True ->
                                filterValues state1 predicate rest
                                    |> Result.map (\( restKept, state2 ) -> ( first :: restKept, state2 ))

                            VBool False ->
                                filterValues state1 predicate rest

                            other ->
                                Err (TypeError { expected = "Bool", got = other })
                    )


{-| `Array.foldl(fn, initial, array)` — left-to-right reduction to a single
value; never mutates `array`, and its result isn't necessarily an array at
all (e.g. summing to a `Number`). `fn` takes `(element, accumulator)`,
matching Elm's own `foldl`/`foldr` argument order, not Squirrel's reversed
`(accumulator, element)`.
-}
arrayFoldl : State -> List Value -> Result RuntimeError ( Value, State )
arrayFoldl state args =
    case args of
        [ fn, initial, VArray id ] ->
            foldValues state fn initial (Array.toList (arrayContents state id))

        [ _, _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


{-| `Array.foldr(fn, initial, array)` — same as `Array.foldl`, but folds
right-to-left; implemented by reversing the element order first and
reusing the same left-to-right walk.
-}
arrayFoldr : State -> List Value -> Result RuntimeError ( Value, State )
arrayFoldr state args =
    case args of
        [ fn, initial, VArray id ] ->
            foldValues state fn initial (List.reverse (Array.toList (arrayContents state id)))

        [ _, _, other ] ->
            Err (TypeError { expected = "Array", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


foldValues : State -> Value -> Value -> List Value -> Result RuntimeError ( Value, State )
foldValues state fn acc values =
    case values of
        [] ->
            Ok ( acc, state )

        first :: rest ->
            callFunction state fn [ first, acc ]
                |> Result.andThen (\( newAcc, state1 ) -> foldValues state1 fn newAcc rest)
