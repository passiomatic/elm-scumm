module Engine.Load exposing
    ( actorId
    , currentActorId
    , fields
    , idValue
    , pushEffect
    , readArray
    , readField
    , sceneId
    , toWorldChange
    )

{-| Reads a Zak-defined value back out into plain Elm data, once a script
has already finished running — the other half of `Engine.Natives`, and
the piece `design/Engine Implementation.md`'s "World loading" section
actually needs: the Elm-side loader driving `Zak.Internal.Interpreter.runIncremental`
reads each script's own returned `Value` back out of the `State` it comes
with (walking `state.heap` from a `VTable`'s id), the same way it already
reads `Boot.zak`'s own manifest.

This needs nothing from `Zak.Internal.Interpreter` itself — only `Zak.Internal.Runtime`'s
already-public `State`/`Value`/`Heap`. `define_actor` (see `Engine.Natives`)
does no accumulation of its own; a defined actor only ever exists as an
ordinary returned `Value`, so reading it back is just ordinary table
field access, done from Elm instead of from Zak.

**Deliberately not a full `Engine.Actor` builder yet.** A real `Actor`
needs `atlas`/`sprites`/`icon` — visual assets a Zak script never
supplies, per the "geometry vs. behavior" split `design/Engine
Implementation.md` already committed to. Turning a harvested `Value`
into a complete `Actor` means merging it with a separately-loaded
geometry asset by id — a whole other piece of work (loading/parsing
that asset at all) that doesn't exist yet. What's here is the one part
of that merge that's actually ready: reading the _behavior_ half back
out reliably.

Currently just enough to prove the round-trip `define_actor` promises —
`readField` (generic) and `actorId` (the one field anything needs so
far). More accessors (`String`/`Number`/`Bool`-typed reads, resolving a
whole nested table) belong here too, added as something real actually
needs them — matching how `Zak.Array`/`Zak.Internal.Library.String` themselves grew, one
evidenced case at a time, not speculatively.

-}

import AltMath.Vector2 as Vector2
import Array
import Dict exposing (Dict)
import Engine exposing (ActorId, SceneId, WorldChange(..))
import Engine.Direction as Direction
import Engine.SceneFx as SceneFx
import Zak.Internal.Runtime exposing (Effect(..), State, Value(..))


{-| The field named `fieldName` on `value`, if `value` is a `VTable` and
that field exists — `Nothing` for either failure, same as `Dict.get`'s
own convention, since there's no equivalent of Zak's own hard
`UndefinedField` error to raise from outside a running script.
-}
readField : State -> Value -> String -> Maybe Value
readField state value fieldName =
    case value of
        VTable id ->
            Dict.get id state.heap
                |> Maybe.andThen (Dict.get fieldName)

        _ ->
            Nothing


{-| The elements of `value`, if it's a `VArray` -- `readField`'s
counterpart for arrays (e.g. the list `_inventory_view` returns).
`Nothing` for anything else.
-}
readArray : State -> Value -> Maybe (List Value)
readArray state value =
    case value of
        VArray id ->
            Dict.get id state.arrayHeap |> Maybe.map Array.toList

        _ ->
            Nothing


{-| The engine id stamped onto a table as `_id` -- an actor's or an
object's (`Engine.ActorId`, stamped by `_create_actor` and `define_scene`).
Leading underscore so it doesn't collide with a game-authored `id` field.
`Nothing` if `value` isn't a table, or has no numeric `_id`.
-}
actorId : State -> Value -> Maybe ActorId
actorId =
    numericId


{-| A room table's engine id (`Engine.SceneId`), stamped as `_id` by
`define_scene` -- the same field as `actorId`, in the rooms' own namespace.
-}
sceneId : State -> Value -> Maybe SceneId
sceneId =
    numericId


numericId : State -> Value -> Maybe Int
numericId state value =
    case readField state value "_id" of
        Just (VNumber id) ->
            Just (round id)

        _ ->
            Nothing


{-| An engine id as the value an effect carries it in (Zak numbers are
`Float`s).
-}
idValue : Int -> Value
idValue id =
    VNumber (toFloat id)


{-| The live "who is the player controlling right now" selection, if
any -- resolves `Actor.select`'s own reserved `_current_actor` global
back into a plain `ActorId`. Moved here (from `Engine.Actor`, alongside
`pushEffect` below) since it's a fully generic `Zak.Internal.Runtime.State`
reader -- no `Engine.Actor.Actor` type involved at all -- and both
`Engine.Actor`'s own natives and `Engine.Scene`'s (`Scene.enter_from`)
need it; keeping it in `Engine.Actor` would have forced `Engine.Scene`
to import `Engine.Actor` to reach it, a real cycle (`Engine.Actor`
already imports `Engine.Scene`).

Reads heap frame `0` directly, not `state.globalFrameId` -- deliberately
the same frame `Engine.Actor.stampCurrentScene` already writes
`_current_scene` into, and for the same reason: `Actor.current()`/
`Scene.current()` are both `NativeZakExpr` functions, and a
`NativeZakExpr`'s own closure environment is fixed to `globalEnv`
(frame `0`) once, at boot (`Zak.Internal.Interpreter.execNative`'s own doc: "it
only captures `globalEnv`"). `state.globalFrameId` is a *child* of frame
`0` (where ordinary top-level `let`s/`define_actor` calls land, so
*they* can see a `bindGlobal`-bound name like `Delores`) -- a parent
frame's own natives can never see into a child frame, so binding
`_current_actor` there instead would leave `Actor.current()` unable to
find it at all. `Engine.Actor`'s own `selectNative` writes here to
match.
-}
currentActorId : State -> Maybe ActorId
currentActorId state =
    Dict.get 0 state.heap
        |> Maybe.andThen (Dict.get "_current_actor")
        |> Maybe.andThen (actorId state)


{-| Appends one `Effect` to `state.pendingEffects` -- the one place every
native across `Engine.Actor`/`Engine.Scene` actually touches `State`,
matching `Zak.Internal.Library.Debug.logNative`'s own inline-append style (no dedicated
push abstraction for a handful of call sites). Moved here alongside
`currentActorId` for the same reason -- fully generic, needed by natives
in both modules, and `Engine.Load` is the one place both already import
without creating a cycle.
-}
pushEffect : String -> List Value -> State -> State
pushEffect name args state =
    { state | pendingEffects = state.pendingEffects ++ [ Effect name args ] }


{-| Every field on `value`, if `value` is a `VTable` — `state.heap` is
already keyed by table id, so this is just the cell itself, not a new
traversal. `Dict.empty` for anything that isn't a `VTable` (matching
`readField`'s own convention: no field ever "exists" on a non-table).
Needed by scene assembly (`design/Engine Implementation.md`'s
"scene assembly" work) to enumerate a `define_scene`-returned table's own
nested object entries by name, something `readField` can't do since it
only reads one already-known field name at a time.
-}
fields : State -> Value -> Dict String Value
fields state value =
    case value of
        VTable id ->
            Dict.get id state.heap
                |> Maybe.withDefault Dict.empty

        _ ->
            Dict.empty


{-| The `Engine.WorldChange` a drained `Effect` (`Engine.Actor`'s own
natives, via `Zak.Internal.Interpreter.drainEffects`) actually describes —
A script's `Debug.log*` line becomes a `ScriptLog`, so it reaches the
console in order with everything else the same script asked for.
`Nothing` for an effect this game doesn't recognize (wrong `name`, wrong
`args` shape), rather than a hard error: by the time an `Effect` reaches
here it's already inert data sitting in `State`, with no script left
running to raise a `RuntimeError` against.

Kept pure and free of any `Zak.Internal.Interpreter` dependency on purpose — this
module already reads `state.heap` directly rather than needing the
interpreter for that, and draining `pendingEffects` itself is the
caller's job (`Main.elm`'s own `tickZak`), the same division of labor it
already has for `Zak.Internal.Interpreter.tick` itself.

`ActorSay` carries the first line and the ones queued after it, all
strings (`Actor.say_line` has already dropped any `nil` line).

`ActorSay`/`ActorWalkToPosition`/`ActorWalkToObject` carry no blocking flag -- matches `Actor.say_line`/
`walk_to` having no blocking argument in their Zak-level signature at all
(see `design/Engine Implementation.md`'s own natives section): starting
something is always fire-and-continue, confirmed directly against
`engines/twp`'s own `actorWalkTo`/`sayLine` natives. Blocking, when a
script wants it, is `Thread.wait_for` plus a `is_walking`/`is_talking` poll --
the real engine's own `breakwhile*` sugar (`design/Zak Built-in
Functions.md`'s `Thread` doc) -- not something these two `WorldChange`s
themselves need to express.
-}
toWorldChange : Effect -> Maybe WorldChange
toWorldChange effect =
    case effect of
        Log level message ->
            Just (ScriptLog level message)

        Effect effectName args ->
            hostChange effectName args


{-| `toWorldChange` for an effect one of this game's own natives queued:
its name and `args`.
-}
hostChange : String -> List Value -> Maybe WorldChange
hostChange effectName args =
    case ( effectName, args ) of
        ( "say_line", (VNumber id) :: (VString text) :: queued ) ->
            Maybe.map (ActorSay (round id) text) (strings queued)

        ( "walk_to_position", [ VNumber id, VNumber x, VNumber y ] ) ->
            Just (ActorWalkToPosition (round id) (Vector2.vec2 x y) Nothing)

        ( "walk_to_position", [ VNumber id, VNumber x, VNumber y, VString dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (Just >> ActorWalkToPosition (round id) (Vector2.vec2 x y))

        ( "walk_to_object", [ VNumber id, VNumber targetId ] ) ->
            Just (ActorWalkToObject (round id) (round targetId))

        ( "shut_up", [] ) ->
            Just SilenceAllActors

        ( "play_animation", [ VNumber id, VString name, VBool loop ] ) ->
            Just (ActorPlayAnimation (round id) name loop)

        ( "set_state", [ VNumber id, VString state, VBool instant ] ) ->
            Just (ActorSetState (round id) state instant)

        ( "create_actor", [ VNumber id, VString name, table ] ) ->
            Just (CreateActor (round id) name table)

        ( "select_actor", [ VNumber id ] ) ->
            Just (SelectActor (round id))

        ( "place_at_position", [ VNumber subjectId, VNumber roomId, VNumber x, VNumber y ] ) ->
            Just (ActorPlaceAtPosition (round subjectId) (round roomId) (Vector2.vec2 x y) Nothing)

        ( "place_at_object", [ VNumber subjectId, VNumber roomId, VNumber targetId ] ) ->
            Just (ActorPlaceAtObject (round subjectId) (round roomId) (round targetId))

        ( "set_costume", [ VNumber id, VString name ] ) ->
            Just (ActorSetCostume (round id) name)

        ( "face", [ VNumber id, VString dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (ActorSetDirection (round id))

        ( "use_position", [ VNumber id, VNumber x, VNumber y, VString dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (ActorSetUsePosition (round id) (Vector2.vec2 x y))

        ( "stop_walking", [ VNumber id ] ) ->
            Just (ActorStopWalking (round id))

        ( "walk_forward", [ VNumber id, VNumber distance ] ) ->
            Just (ActorWalkForward (round id) distance)

        ( "set_hotspot", [ VNumber id, VNumber x1, VNumber y1, VNumber x2, VNumber y2 ] ) ->
            Just (ActorSetHotspot (round id) { x = x1, y = y1, width = x2 - x1, height = y2 - y1 })

        ( "set_layer_visible", [ VNumber id, VString layer, VBool visible ] ) ->
            Just (ActorSetLayerVisible (round id) layer visible)

        ( "set_ignores_walkboxes", [ VNumber id, VBool ignoresWalkboxes ] ) ->
            Just (ActorSetIgnoresWalkboxes (round id) ignoresWalkboxes)

        ( "set_interactive", [ VNumber id, VBool interactive ] ) ->
            Just (ActorSetInteractive (round id) interactive)

        ( "enter_scene", [ VNumber subjectId, VNumber doorId ] ) ->
            Just (ChangeRoom (round subjectId) (round doorId))

        ( "start_fx", [ VString name, VNumber time ] ) ->
            SceneFx.fromName name time |> Maybe.map StartFx

        _ ->
            Nothing


{-| `Just` the texts if every value is a string.
-}
strings : List Value -> Maybe (List String)
strings values =
    List.foldr
        (\value result ->
            case value of
                VString text ->
                    Maybe.map ((::) text) result

                _ ->
                    Nothing
        )
        (Just [])
        values
