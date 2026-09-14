module Engine.Natives exposing (natives)

{-| Game-specific natives bridging Zak scripts into this engine — see
`design/Engine Implementation.md`'s "`define_room` / `define_actor`"
section for the design this implements (`define_scene` there is what that
section calls `define_room` — renamed to match the `Room` → `Scene`
generalization `Engine.Scene` already uses). Unlike `Zak.Math`/
`Zak.String`/`Zak.Debug`/`Zak.Globals`, these are never unconditional: a
caller wires this dict in explicitly (the same way any other game
supplies its own natives), it's never merged in by `Zak.Interpreter`
itself.

**Neither `define_actor` nor `define_scene` needs any Elm code at all.**
The original design for `define_actor` assumed a `NativeFunction` reading
the table's heap-backed fields directly, to auto-pick a default verb and
scan for a `verb_*` prefix (the one thing pure Zak genuinely can't do —
there's no `Table.keys`). But `design/Overview.md`'s own committed
example (`define_actor("Taylor", { health = 100, talk_to = function(self): ... end })`)
doesn't touch verb-scanning at all — it's just "stamp an id onto a
table and hand it back." That's fully expressible in Zak itself, so it's
a `NativeZakExpr`, the same way `Math.abs` is Zak source rather than a
`NativeFunction`. `define_scene` is currently the exact same shape, for
the exact same reason — see its own stub-status note below.

Also unlike `Zak.Math`, neither of these **accumulates anything
anywhere** — no `Zak.Runtime.State` extension, no registry.
`design/Overview.md` itself restricts `define_actor` to a "world/actor-
definition context" (never callable from a runtime verb script) —
enforced structurally here, by this dict simply never being passed to
whatever native set a future verb-execution call path ends up using,
rather than by a runtime check. "Registering" something happens later and
entirely outside script execution: the Elm-side loader that drives
`runIncremental` reads each script's own top-level `return` value back out
of the final `State` it receives (walking `state.heap` from the returned
`VTable`'s id) — the same pattern `design/Engine Implementation.md`'s
"World loading" section already established for `Boot.zak`'s own
manifest. That harvesting step — turning a returned Zak table into a
real `Engine.Actor`/scene-behavior value — is real, substantial,
not-yet-written Elm code, but it doesn't belong in this module: it runs
once, after a script has already finished, not as something a running
script calls.

**`define_scene` is currently a stub, deliberately not yet doing the one
thing that actually makes it different from `define_actor`.**
`design/Engine Implementation.md`'s own "Nesting vs. the runtime model"
section already decided that `define_scene` needs to _flatten_ each
nested `define_object(...)` call in its table into its own entry, tagged
with this scene's own id — that flattening isn't implemented here yet
(`define_object` itself doesn't exist yet either). Right now
`define_scene(name, table)` does exactly what `define_actor` does:
stamps `_id = name` and hands the table back unchanged, nested objects
and all, un-flattened. Good enough to start loading a scene's top-level
fields (`enter`/`exit`/whatever else) and to have something to design the
flattening step against, not a finished implementation.

**Whether flattening belongs in `define_scene` at all is now genuinely
open**, not just unimplemented — see `design/Engine Implementation.md`'s
"Cross-checking against a real, related engine" section: the real
ScummVM `engines/twp` source (a modern reimplementation of the actual
Thimbleweed Park engine) has no separate `defineObject` native at all —
`defineRoom` loads geometry, then scans every key-value pair already
sitting in the room's own table and promotes each one to a real object
after the fact, driven by structural presence (an `icon` field, a name
matching the loaded geometry), the same way verb availability already is
here. A nested table under a `define_scene` call might not need
flattening _by_ `define_scene` at all — the Elm-side loader could do the
same post-load promotion instead, once it exists.

**`define_object` is now a real, distinct native — matching Dinky's own
`DEFINE_OBJECT`/`DEFINE_ACTOR`/`DEFINE_ROOM` three-way split, rather than
overloading `define_actor` for both real actors and generic room
objects.** Currently the exact same stub shape as `define_actor`/
`define_scene` (stamp `_id`, hand the table back unchanged) — for the
same reason `define_scene` is: nothing here needs it to do more yet.
**The intended, not-yet-built difference**: `define_object` should
eventually supply *default* verb behavior — the generic "Nothing
special."/"It doesn't seem to work." replies `Engine.Actor.elmDispatch`
currently hardcodes in Elm for any verb an object's own table doesn't
define a handler for. Moving that into `define_object` itself (as
Zak-authored defaults merged onto the table, rather than an Elm
case-expression) is the direction, so `elmDispatch` can eventually be
retired — an open point, not designed or implemented here, same as
`define_scene`'s own flattening question above.

**Known, deliberately deferred gaps** (surfaced by actually trying to
implement `define_actor` against `design/Bank.zak`'s real content, not
just its committed example):

  - `Bank.zak` names its verbs `verb_lookat`/`verb_dial`/`verb_kick`
    (solid spelling, no underscore) — this project's own port instead
    uses underscored compound names (`verb_look_at`), a deliberate
    divergence from the real source, not an inconsistency to resolve.
    `design/Bank.zak` itself is design-only content, never actually
    loaded by the live game (unlike `src/Game/Diner.zak`, which already
    uses the underscored convention) — still unreconciled, but harmless
    since nothing runs it.
  - **Resolved**: `Bank.zak`'s `verb_dial`/`verb_kick` are custom,
    game-specific verbs — `Engine.Verb` used to be a closed 8-variant
    type with no room for them (`Walk | Look | Use | UseWith | Talk |
    PickUp | Open | Close`). It's now `Engine.VerbId`, a plain `String`
    alias (matching `ActorId`/`RoomId`'s own convention) — a custom verb
    is just a `VerbId` with no dedicated constant, flowing through
    `Engine.Actor.runScript`/`zakDispatch` exactly like any of `Verb.elm`'s
    own named ones. See that module and `Engine.Actor.defaultVerb`.

-}

import Dict exposing (Dict)
import Engine.Actor as Actor
import Zak.Runtime exposing (NativeValue(..), RuntimeError(..), State, Value(..))


natives : Dict String NativeValue
natives =
    Dict.fromList
        [ ( "define_actor"
          , NativeFunction defineActor
          )
        , ( "define_scene"
          , NativeZakExpr
                """
                function(name, table):
                    table._id = name
                    return table
                end
                """
          )
        , ( "define_object"
          , NativeZakExpr
                """
                function(name, table):
                    table._id = name
                    return table
                end
                """
          )
        ]


{-| `define_actor(name, table)` — no longer a pure structural passthrough:
real DeloresDev source settles that actor *definition* and *creation* are
the same script-level act (`Scripts/Helpers/ActorHelpers.dinky`'s
`_defineActor`, which every real `DEFINE_ACTOR(...)` call runs, stamps
the table's identity *and* calls a real engine native,
`createActor(name, actor, actor?.default_costume)`, right there in the
middle of defining it — there is no separate host-side step that
hand-seeds an actor's existence the way `World.elm` used to here).

Stamps `_id` via a direct heap write — the same "read/write `state.heap`
directly" pattern `Engine.Load.readField`/`Engine.Boot.collectNested`
already use, not a new one — mirroring exactly what the old
`NativeZakExpr`'s own `table._id = name` assignment did, just from Elm
instead of from a Zak-level assignment. Then pushes a `"create_actor"`
effect naming this same table, the same way `Actor.say_line`/`walk_to`
already push effects that become `WorldChange`s — `Engine.Boot`'s own
`attachBehaviors` is what actually drains this one and inserts a real
`Engine.Actor` into `model.actors`, since that's a *loading-time*
concern, not a live verb-execution one (see this module's own doc above
for why `define_actor` otherwise needs no `pendingChanges`/`WorldChange`
machinery at all).
-}
defineActor : State -> List Value -> Result RuntimeError ( Value, State )
defineActor state args =
    case args of
        [ VString name, (VTable id) as table ] ->
            let
                fields =
                    Dict.get id state.heap |> Maybe.withDefault Dict.empty

                stateWithId =
                    { state | heap = Dict.insert id (Dict.insert "_id" (VString name) fields) state.heap }
            in
            Ok ( table, Actor.pushEffect "create_actor" [ VString name, table ] stateWithId )

        [ VString _, other ] ->
            Err (TypeError { expected = "a table", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })
