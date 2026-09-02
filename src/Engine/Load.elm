module Engine.Load exposing
    ( actorId
    , fields
    , readField
    )

{-| Reads a Zak-defined value back out into plain Elm data, once a script
has already finished running — the other half of `Engine.Natives`, and
the piece `design/Engine Implementation.md`'s "World loading" section
actually needs: the Elm-side loader driving `Zak.Interpreter.runIncremental`
reads each script's own returned `Value` back out of the `State` it comes
with (walking `state.heap` from a `VRecord`'s id), the same way it already
reads `Boot.zak`'s own manifest.

This needs nothing from `Zak.Interpreter` itself — only `Zak.Runtime`'s
already-public `State`/`Value`/`Heap`. `define_actor` (see `Engine.Natives`)
does no accumulation of its own; a defined actor only ever exists as an
ordinary returned `Value`, so reading it back is just ordinary record
field access, done from Elm instead of from Zak.

**Deliberately not a full `Engine.ActorDef` builder yet.** A real
`ActorDef` (`Engine.elm:136-142`) needs `atlas`/`sprites`/`icon` —
visual assets a Zak script never supplies, per the "geometry vs.
behavior" split `design/Engine Implementation.md` already committed to.
Turning a harvested `Value` into a complete `ActorDef` means merging it
with a separately-loaded geometry asset by id — a whole other piece of
work (loading/parsing that asset at all) that doesn't exist yet. What's
here is the one part of that merge that's actually ready: reading the
_behavior_ half back out reliably.

Currently just enough to prove the round-trip `define_actor` promises —
`readField` (generic) and `actorId` (the one field anything needs so
far). More accessors (`String`/`Number`/`Bool`-typed reads, resolving a
whole nested record) belong here too, added as something real actually
needs them — matching how `Zak.Array`/`Zak.String` themselves grew, one
evidenced case at a time, not speculatively.

-}

import Dict exposing (Dict)
import Zak.Runtime exposing (State, Value(..))


{-| The field named `fieldName` on `value`, if `value` is a `VRecord` and
that field exists — `Nothing` for either failure, same as `Dict.get`'s
own convention, since there's no equivalent of Zak's own hard
`UndefinedField` error to raise from outside a running script.
-}
readField : State -> Value -> String -> Maybe Value
readField state value fieldName =
    case value of
        VRecord id ->
            Dict.get id state.heap
                |> Maybe.andThen (Dict.get fieldName)

        _ ->
            Nothing


{-| The `id` field `define_actor` stamps onto every record it returns —
`Nothing` if `value` isn't a record `define_actor` actually produced (no
`id` field, or `id` isn't a `String`).
-}
actorId : State -> Value -> Maybe String
actorId state value =
    case readField state value "id" of
        Just (VString id) ->
            Just id

        _ ->
            Nothing


{-| Every field on `value`, if `value` is a `VRecord` — `state.heap` is
already keyed by record id, so this is just the cell itself, not a new
traversal. `Dict.empty` for anything that isn't a `VRecord` (matching
`readField`'s own convention: no field ever "exists" on a non-record).
Needed by scene assembly (`design/Engine Implementation.md`'s
"scene assembly" work) to enumerate a `define_scene`-returned record's own
nested object entries by name, something `readField` can't do since it
only reads one already-known field name at a time.
-}
fields : State -> Value -> Dict String Value
fields state value =
    case value of
        VRecord id ->
            Dict.get id state.heap
                |> Maybe.withDefault Dict.empty

        _ ->
            Dict.empty
