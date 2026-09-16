module Engine.Boot exposing (attachBehaviors, sourceUrls)

{-| Runs every real `.zak` source named in `sourceUrls`, fetched over HTTP
and handed in by the caller (see `Main.elm`'s `LoadingModel.zakSources`/
`Engine.Assets.fetchText`) once, at boot, into one shared world, then
attaches whatever it defined to the matching Elm `Actor`/`Scene` values --
the last missing piece of "the Zak path": `Actor.zakDispatch`/
`Engine.Actor`'s natives, and `Scene.runEnter`/`runExit`, have all been
live and tested, but nothing ever actually populated a real actor's or
scene's `zakBehavior` in the running game until this module.

Used to keep a hand-maintained *compiled-in* copy of `Boot.zak`/
`Diner.zak`'s own content here instead of fetching the real files --
"a deliberate, temporary duplication... the smallest possible slice that
proves parse/run/harvest/attach/dispatch actually fires in the live
game, without also building a fetch pipeline." That pipeline exists now
(`Engine.Assets`), so this module goes back to being what its own name
always promised: given real sources, attach real behavior. Fetching them
is `Main.elm`'s job (same as every other JSON/text asset), not this
module's -- `attachBehaviors` stays pure and synchronous, only taking one
new parameter (the already-fetched source texts, in `sourceUrls`'s
order) instead of reading a module-level constant.

Deliberately a separate module from `Engine.Load` rather than an addition
to it: `Engine.Load`'s own doc is explicit that it "needs nothing from
`Zak.Interpreter` itself" -- it only ever reads state something else
already produced. This module *runs* scripts
(`Zak.Interpreter.runIncremental`), a different, one-time boot-time
responsibility; keeping it separate preserves `Engine.Load`'s existing
purity boundary instead of blurring it.
-}

import Engine.Actor as Actor
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, SceneId, WorldChange(..))
import Engine.Load as Load
import Engine.Scene as Scene exposing (Scene)
import List.Zipper as Zipper exposing (Zipper)
import Set exposing (Set)
import Zak.Interpreter as Interpreter
import Zak.Runtime exposing (Env(..), State, Value(..))


{-| Every real `.zak` file this boots into the shared world, in the fixed
order later `let`s may reference earlier ones (`Diner.zak`/`AStreet.zak`/
`MainStreet.zak` each reference `Hero`, defined in `Boot.zak`). `Main.elm`
fetches each of these (`Engine.Assets.fetchText`) and passes the results,
in this same order, to `attachBehaviors`.
-}
sourceUrls : List String
sourceUrls =
    [ "./src/Game/Helpers.zak"
    , "./src/Game/Boot.zak"
    , "./src/Game/Diner.zak"
    , "./src/Game/AStreet.zak"
    , "./src/Game/MainStreet.zak"
    ]


{-| Runs every given source, in order, into the given world (`env`/`state`,
as returned by `Zak.Interpreter.initialWorld` and threaded through every
`runIncremental` call since), then attaches whatever got defined to the
matching Elm `Actor` (by id) or `Scene` (by id) via
`Actor.setZakBehavior`/`Scene.setZakBehavior`. `sources` is expected to be
the real file contents named by `sourceUrls`, already fetched, in that
same order -- this function itself does no fetching and knows nothing
about HTTP.

No `return`-ed manifest needed: every top-level `let` any of `sources`
writes lands in the one heap-backed frame `env` points to (`Env frameId
_`) -- reading `state.heap` at that id back out, after running everything,
gives every top-level name defined so far. Each top-level value is then
searched recursively (`collectNested`, below) for further `_id`-stamped
tables sitting as *its own* fields -- e.g. a `define_object(...)` nested
inside a `define_scene`'s own table, matching real Dinky's own nesting
convention (`Diner.dinky`'s `hotDog1 = DEFINE_OBJECT({...})` sitting
inside `DEFINE_ROOM("Diner", {...})`) -- not just top-level `let`s
themselves. Every candidate found, at any depth, is filtered down to real
actor/scene tables via the already-existing `Engine.Load.actorId` and
checked against the actors `Dict` first, then against the rooms
`Zipper` -- the same `_id` stamp is used by `define_actor`/`define_scene`/
`define_object` alike, so nothing here needs to know in advance which
kind of thing a given name turns out to be, or how deeply nested it was
written.

An id `sources` defines with no matching Elm actor or room, or an
actor/room with no matching Zak definition, is left exactly as it was --
same "structural presence, no hard error" precedent
`Engine.Load.toWorldChange` already follows for effects.
-}
attachBehaviors : List String -> Env -> State -> Dict ActorId Actor -> Zipper Scene -> Result Interpreter.Error ( Dict ActorId Actor, Zipper Scene, State )
attachBehaviors sources env state actors rooms =
    runAll env state sources
        |> Result.map
            (\finalState ->
                let
                    ( effects, drainedState ) =
                        Interpreter.drainEffects finalState

                    newActors =
                        List.foldl applyBootChange actors (List.filterMap Load.toWorldChange effects)
                in
                attachAll env drainedState newActors rooms
            )


{-| Drains whatever effects running every `sources` file queued (real
actors are now *created* by running Zak, not seeded by `World.elm` --
see `Engine.Natives.defineActor`'s own doc) and applies the ones that make
sense at boot, directly against the `Dict ActorId Actor` this module
already threads through -- there's no `PlayingModel` yet to route these
through `Main.elm`'s `applyChangesHelp` the way a live, in-game effect
would be. Reuses `Zak.Interpreter.drainEffects`/`Engine.Load.toWorldChange`
verbatim, the exact same functions `Actor.callVerb`/`Main.elm`'s `tickZak`
already use for that live-play path.

**A real bug already happened here once, worth flagging so it doesn't
happen again**: `define_actor`'s own Zak source unconditionally pushes a
`set_hotspot` effect for every actor it defines (see `Engine.Natives`'s
own doc), which drains to `ActorSetHotspot` here at boot the same way it
does in `Main.elm`'s live path -- but this function's own `case` didn't
originally have a branch for it, silently falling through to the `_ ->
actors` wildcard, so every boot-defined actor (Delores, Coroner) kept a
zero-size hotspot despite `define_actor` visibly "setting" one. Caught by
live-clicking the running game, not by any test (every existing test
here asserts on the `WorldChange` list itself, never on whether every
`WorldChange` variant this module *could* receive has a real branch).
**Any future `WorldChange` a Zak-side native can push before a
`PlayingModel` exists needs a branch here too, not just in `Main.elm`'s
`applyChangesHelp`** -- these are two separate consumers of the same
`WorldChange` type, one for boot-time (this function), one for live play,
and adding a case to one is not adding it to the other.

Anything else a `.zak` file's own top-level code happened to push (it
shouldn't, but nothing stops it) is silently ignored here -- the same
"structural presence, no hard error" precedent this module already
follows for everything else. `ActorPlaceAt` here is deliberately
anchor-naive (a raw position set, no `anchorOffset` adjustment) --
costume assets haven't been fetched yet at this point in boot (that
happens later, in `Main.elm`'s `tryStartPlaying`), so there's no real
`sourceSize` to resolve anyway. The same `WorldChange` gets a full,
anchor-aware application later, in `Main.elm`'s `applyChangesHelp`, for
any live, in-game `Actor.actor_at` call -- Elm's own exhaustiveness check
requires that branch to exist regardless of whether boot-time placement
ever uses it.
-}
applyBootChange : WorldChange -> Dict ActorId Actor -> Dict ActorId Actor
applyBootChange change actors =
    case change of
        CreateActor id value ->
            Dict.insert id (Actor.make id id |> Actor.setZakBehavior value) actors

        ActorPlaceAt actorId roomId pos ->
            Dict.update actorId (Maybe.map (\a -> { a | roomId = Just roomId, position = pos })) actors

        ActorSetHotspot actorId rect ->
            Dict.update actorId (Maybe.map (Actor.setHotspot rect)) actors

        ActorSetLayerVisible actorId layer visible ->
            Dict.update actorId (Maybe.map (Actor.setLayerVisible layer visible)) actors

        ActorSetIgnoresWalkboxes actorId ignoresWalkboxes ->
            Dict.update actorId (Maybe.map (Actor.setIgnoresWalkboxes ignoresWalkboxes)) actors

        _ ->
            actors


runAll : Env -> State -> List String -> Result Interpreter.Error State
runAll env state remaining =
    case remaining of
        [] ->
            Ok state

        source :: rest ->
            Interpreter.runIncremental env state source
                |> Result.andThen (\( _, state1 ) -> runAll env state1 rest)


attachAll : Env -> State -> Dict ActorId Actor -> Zipper Scene -> ( Dict ActorId Actor, Zipper Scene, State )
attachAll env state actors rooms =
    case env of
        Env frameId _ ->
            let
                worldFrame =
                    Dict.get frameId state.heap |> Maybe.withDefault Dict.empty

                candidates =
                    Dict.values worldFrame
                        |> List.concatMap (collectNested state Set.empty)

                ( newActors, newRooms ) =
                    List.foldl
                        (\value ( accActors, accRooms ) ->
                            case Load.actorId state value of
                                Just id ->
                                    if Dict.member id accActors then
                                        ( Dict.update id (Maybe.map (Actor.setZakBehavior value)) accActors, accRooms )

                                    else
                                        ( accActors, updateRoomById id (Scene.setZakBehavior value) accRooms )

                                Nothing ->
                                    ( accActors, accRooms )
                        )
                        ( actors, rooms )
                        candidates
            in
            ( newActors, newRooms, state )


{-| `value` itself, plus every `VTable` reachable by recursively walking
its own fields (`Engine.Load.fields`) -- so `attachAll` can discover a
`define_object(...)` sitting as a field *inside* a `define_scene`'s own
table (a real, top-level-bound value already), not just top-level `let`
bindings themselves. `visited` guards against an accidental table cycle
(a script assigning `t.self = t`) turning this into an infinite loop --
structurally impossible for any real `DEFINE_ROOM`-shaped content, but
cheap to guard regardless, matching this module's own "structural
presence, no hard error" precedent elsewhere. Harmless for every actor
with no such nested fields (Delores, Sheriff, ...): `Load.fields` just
returns their ordinary verb/data fields, none of which are themselves
`_id`-stamped tables, so nothing extra gets attached for them.
-}
collectNested : State -> Set Int -> Value -> List Value
collectNested state visited value =
    case value of
        VTable id ->
            if Set.member id visited then
                []

            else
                value
                    :: (Load.fields state value
                            |> Dict.values
                            |> List.concatMap (collectNested state (Set.insert id visited))
                       )

        _ ->
            []


updateRoomById : SceneId -> (Scene -> Scene) -> Zipper Scene -> Zipper Scene
updateRoomById id fn rooms =
    Zipper.map
        (\room ->
            if room.name == id then
                fn room

            else
                room
        )
        rooms
