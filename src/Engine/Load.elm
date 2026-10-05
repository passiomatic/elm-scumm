module Engine.Load exposing
    ( actorId
    , currentActorId
    , fields
    , idValue
    , pushEffect
    , readArray
    , readField
    , reservedGlobal
    , sceneId
    , toWorldChange
    )

{-| Reads a Zak-defined value back out into plain Elm data, once a script
has already finished running — the other half of `Engine.Natives`, and
the piece `design/Engine Implementation.md`'s "World loading" section
actually needs: the Elm-side loader driving `Zak.run`
reads each script's own returned `Value` back out of the `World` it comes
with (`Zak.getField`/`Zak.fields`/`Zak.items`), the same way it already
reads `Boot.zak`'s own manifest.

This runs no Zak code itself — it only reads a `World` something else
already produced. `define_actor` (see `Engine.Natives`)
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
needs them — matching how Zak's own `Array`/`String` libraries grew, one
evidenced case at a time, not speculatively.

-}

import AltMath.Vector2 as Vector2
import Dict exposing (Dict)
import Engine exposing (ActorId, SceneId, WorldChange(..))
import Engine.Direction as Direction
import Engine.SceneFx as SceneFx
import Zak exposing (Effect(..), RuntimeError(..), Value(..), World)


{-| The field named `fieldName` on `value`, if `value` is a `Table` and
that field exists — `Nothing` for either failure, same as `Dict.get`'s
own convention, since there's no equivalent of Zak's own hard
`UndefinedField` error to raise from outside a running script.
-}
readField : World -> Value -> String -> Maybe Value
readField world value fieldName =
    Zak.getField fieldName value world


{-| The elements of `value`, if it's an `Array` -- `readField`'s
counterpart for arrays (e.g. the list `_inventory_view` returns).
`Nothing` for anything else.
-}
readArray : World -> Value -> Maybe (List Value)
readArray world value =
    Zak.items value world


{-| The engine id stamped onto a table as `_id` -- an actor's or an
object's (`Engine.ActorId`, stamped by `_create_actor` and `define_scene`).
Leading underscore so it doesn't collide with a game-authored `id` field.
`Nothing` if `value` isn't a table, or has no numeric `_id`.
-}
actorId : World -> Value -> Maybe ActorId
actorId =
    numericId


{-| A room table's engine id (`Engine.SceneId`), stamped as `_id` by
`define_scene` -- the same field as `actorId`, in the rooms' own namespace.
-}
sceneId : World -> Value -> Maybe SceneId
sceneId =
    numericId


numericId : World -> Value -> Maybe Int
numericId world value =
    case readField world value "_id" of
        Just (Number id) ->
            Just (round id)

        _ ->
            Nothing


{-| An engine id as the value an effect carries it in (Zak numbers are
`Float`s).
-}
idValue : Int -> Value
idValue id =
    Number (toFloat id)


{-| The live "who is the player controlling right now" selection, if
any -- resolves `Actor.select`'s own reserved `_current_actor` global
back into a plain `ActorId`. Moved here (from `Engine.Actor`, alongside
`pushEffect` below) since it's a fully generic `Zak.World`
reader -- no `Engine.Actor.Actor` type involved at all -- and both
`Engine.Actor`'s own natives and `Engine.Scene`'s (`Scene.enter_from`)
need it; keeping it in `Engine.Actor` would have forced `Engine.Scene`
to import `Engine.Actor` to reach it, a real cycle (`Engine.Actor`
already imports `Engine.Scene`).

`Actor.select` sets it with `Zak.setGlobal`; until then it isn't
defined, and this is `Nothing`.
-}
currentActorId : World -> Maybe ActorId
currentActorId world =
    Zak.getGlobal "_current_actor" world
        |> Maybe.andThen (actorId world)



{-| A native giving back the reserved global `name` (`_current_actor`,
`_current_scene`), which the game sets with `Zak.setGlobal`. Before
anything sets it, it fails with `UndefinedName`, like any other
undefined name. An Elm native rather than a `Zak.nativeExpression`: a
native expression only sees natives, not the globals the game sets.
-}
reservedGlobal : String -> List Value -> World -> Result RuntimeError ( Value, World )
reservedGlobal name args world =
    case args of
        [] ->
            case Zak.getGlobal name world of
                Just value ->
                    Ok ( value, world )

                Nothing ->
                    Err (UndefinedName name)

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })

{-| Queues one `Effect` for the game (`Zak.emitEffect`) -- the one way
every native across `Engine.Actor`/`Engine.Scene` asks the game to do
something. Kept here alongside `currentActorId` -- needed by natives in
both modules, and `Engine.Load` is the one place both already import
without creating a cycle.
-}
pushEffect : String -> List Value -> World -> World
pushEffect name args world =
    Zak.emitEffect name args world


{-| Every field on `value`, if `value` is a `Table`. `Dict.empty` for
anything that isn't a `Table` (matching
`readField`'s own convention: no field ever "exists" on a non-table).
Needed by scene assembly (`design/Engine Implementation.md`'s
"scene assembly" work) to enumerate a `define_scene`-returned table's own
nested object entries by name, something `readField` can't do since it
only reads one already-known field name at a time.
-}
fields : World -> Value -> Dict String Value
fields world value =
    Zak.fields value world
        |> Maybe.withDefault Dict.empty


{-| The `Engine.WorldChange` a taken `Effect` (`Engine.Actor`'s own
natives, via `Zak.takeEffects`) actually describes —
A script's `Debug.log*` line becomes a `ScriptLog`, so it reaches the
console in order with everything else the same script asked for.
`Nothing` for an effect this game doesn't recognize (wrong `name`, wrong
`args` shape), rather than a hard error: by the time an `Effect` reaches
here it's already inert data taken out of the world, with no script left
running to raise a `RuntimeError` against.

Kept pure on purpose — taking the effects out of the world is the
caller's job (`Main.elm`'s own `tickZak`), the same division of labor it
already has for `Zak.tick` itself.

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
        ( "say_line", (Number id) :: (String text) :: queued ) ->
            Maybe.map (ActorSay (round id) text) (strings queued)

        ( "walk_to_position", [ Number id, Number x, Number y ] ) ->
            Just (ActorWalkToPosition (round id) (Vector2.vec2 x y) Nothing)

        ( "walk_to_position", [ Number id, Number x, Number y, String dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (Just >> ActorWalkToPosition (round id) (Vector2.vec2 x y))

        ( "walk_to_object", [ Number id, Number targetId ] ) ->
            Just (ActorWalkToObject (round id) (round targetId))

        ( "shut_up", [] ) ->
            Just SilenceAllActors

        ( "play_animation", [ Number id, String name, Bool loop ] ) ->
            Just (ActorPlayAnimation (round id) name loop)

        ( "set_state", [ Number id, String state, Bool instant ] ) ->
            Just (ActorSetState (round id) state instant)

        ( "create_actor", [ Number id, String name, table ] ) ->
            Just (CreateActor (round id) name table)

        ( "select_actor", [ Number id ] ) ->
            Just (SelectActor (round id))

        ( "place_at_position", [ Number subjectId, Number roomId, Number x, Number y ] ) ->
            Just (ActorPlaceAtPosition (round subjectId) (round roomId) (Vector2.vec2 x y) Nothing)

        ( "place_at_object", [ Number subjectId, Number roomId, Number targetId ] ) ->
            Just (ActorPlaceAtObject (round subjectId) (round roomId) (round targetId))

        ( "set_costume", [ Number id, String name ] ) ->
            Just (ActorSetCostume (round id) name)

        ( "face", [ Number id, String dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (ActorSetDirection (round id))

        ( "use_position", [ Number id, Number x, Number y, String dirString ] ) ->
            Direction.fromString dirString |> Maybe.map (ActorSetUsePosition (round id) (Vector2.vec2 x y))

        ( "stop_walking", [ Number id ] ) ->
            Just (ActorStopWalking (round id))

        ( "walk_forward", [ Number id, Number distance ] ) ->
            Just (ActorWalkForward (round id) distance)

        ( "set_hotspot", [ Number id, Number x1, Number y1, Number x2, Number y2 ] ) ->
            Just (ActorSetHotspot (round id) { x = x1, y = y1, width = x2 - x1, height = y2 - y1 })

        ( "set_layer_visible", [ Number id, String layer, Bool visible ] ) ->
            Just (ActorSetLayerVisible (round id) layer visible)

        ( "set_ignores_walkboxes", [ Number id, Bool ignoresWalkboxes ] ) ->
            Just (ActorSetIgnoresWalkboxes (round id) ignoresWalkboxes)

        ( "set_interactive", [ Number id, Bool interactive ] ) ->
            Just (ActorSetInteractive (round id) interactive)

        ( "enter_scene", [ Number subjectId, Number doorId ] ) ->
            Just (ChangeRoom (round subjectId) (round doorId))

        ( "start_fx", [ String name, Number time ] ) ->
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
                String text ->
                    Maybe.map ((::) text) result

                _ ->
                    Nothing
        )
        (Just [])
        values
