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

**`define_scene`/`define_object` need no Elm code at all** — just "stamp
an id onto a table and hand it back," fully expressible in Zak itself, so
both are a `NativeZakExpr`, the same way `Math.abs` is Zak source rather
than a `NativeFunction`.

**`define_actor` is different: real Zak source, but calling one small Elm
primitive it genuinely can't do without.** Porting DeloresDev's own
`ActorHelpers.dinky`'s `_defineActor` (the function every real
`DEFINE_ACTOR(...)` call runs) settled this split: everything about
*orchestrating* actor definition — merging a shared `_base_actor`
template, giving every actor a default hotspot, calling the actor's own
`init` if it defines one — is ordinary Zak, calling other already-real
natives (`Table.clone`/`Table.each`/`Actor.set_hotspot`/`type`). Only
stamping `_id` via a direct heap write and pushing the `create_actor`
effect genuinely need raw `Zak.Runtime.State` access no Zak-level
function has — that one small piece stays a `NativeFunction`,
`_create_actor` (leading-underscore "semi-private" naming, see
`Zak/Lexer.elm`'s identifier doc), called *from* `define_actor`'s own Zak
body rather than replacing it.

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
`define_scene(name, table)` stamps `_id = name`, registers `name` as a
global (`_register_global` -- needed once a scene's own definition can be
deferred into a function called from `Boot.zak`'s `main()`, not just run
immediately at import time), and hands the table back unchanged, nested
objects and all, un-flattened. Good enough to start loading a scene's
top-level fields (`enter`/`exit`/whatever else) and to have something to
design the flattening step against, not a finished implementation.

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
        [ ( "_create_actor"
          , NativeFunction createActor
          )
        , ( "_register_global"
          , NativeFunction registerGlobal
          )
        , ( "_base_actor"
          , NativeZakExpr
                """
                {
                    talkColor = function(self):
                        if Table.member?(self, "talk_color"):
                            return self.talk_color
                        end
                        return "#ffffffff"
                    end,
                    enter = function(self): return nil end,
                    exit = function(self): return nil end,
                    hide_default_layers = function(self):
                        Actor.hide_layer(self, "foil_hat")
                        Actor.hide_layer(self, "pirate_hat")
                        Actor.hide_layer(self, "splash")
                        Actor.hide_layer(self, "eyes_left")
                        Actor.hide_layer(self, "eyes_right")
                        Actor.show_layer(self, "head1")
                        Actor.hide_layer(self, "head2")
                        Actor.hide_layer(self, "head3")
                        Actor.hide_layer(self, "head4")
                        Actor.hide_layer(self, "head5")
                        Actor.hide_layer(self, "head6")
                        return nil
                    end
                }
                """
          )
        , ( "define_actor"
          , NativeZakExpr
                """
                function(name, table):
                    let actor = Table.clone(_base_actor)
                    Table.each(table, function(key, value):
                        Table.set(actor, key, value)
                        return nil
                    end)
                    _create_actor(name, actor)
                    actor.hide_default_layers(actor)
                    # The real reference's own literal (`actorHotspot(actor,
                    # point(-18,0), point(18,70))`) is authored in ITS OWN
                    # engine's convention: actor origin at the feet, local Y
                    # increasing upward -- (0,0) at the feet, (*,70) near the
                    # head. This engine's own `actor.position` is the
                    # rendered costume's CENTER, not the feet (`frameEntity`
                    # centers every frame on `position` -- see `Actor.
                    # absAnchor`'s own doc), and `Actor.hotspot` is a plain
                    # top-down-additive offset *from that center*
                    # (`absHotspot`) -- porting the raw numbers verbatim put
                    # the hotspot's top edge at the sprite's vertical
                    # midpoint (chest height) and its bottom edge 20px past
                    # the actual feet, a real, visible bug (confirmed live:
                    # the hotspot debug overlay sat clearly lower than the
                    # sprite). Every `define_actor`-defined costume currently
                    # shares the same real 64x100 size (confirmed: Delores'
                    # and Coroner's own SpriteSheets agree exactly) with the
                    # default anchor (0.5, 1.0) -- feet sit 50px below
                    # center -- so converting feet-relative/Y-up (0..70) into
                    # center-relative/Y-down gives (-20..50): the bottom edge
                    # now lands exactly on the feet, the top edge 20px above
                    # center (roughly shoulder height), matching the real
                    # reference's own "excludes the head" shape, just
                    # correctly anchored. A future actor with a different
                    # costume size would need its own override (same
                    # limitation the original, unconditional-for-every-actor
                    # literal already had).
                    Actor.set_hotspot(actor, { x = -18, y = -20 }, { x = 18, y = 50 })
                    if Table.member?(actor, "init") and type(actor.init) == "function":
                        actor.init(actor)
                    end
                    return actor
                end
                """
          )
        , ( "define_scene"
          , NativeZakExpr
                """
                function(name, table):
                    table._id = name
                    _register_global(name, table)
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


{-| `_create_actor(name, table)` — the one piece of `define_actor`'s own
Zak source (above) that genuinely can't be Zak itself: stamping `_id` via
a direct heap write, pushing the `"create_actor"` effect that
`Main.elm`'s own `applyChangesHelp` later drains into a real
`Engine.Actor` in `model.actors`, and (see `bindGlobal`'s own doc)
registering `name` as a global too — real DeloresDev source settles that
actor *definition* and *creation* are the same script-level act
(`Scripts/Helpers/ActorHelpers.dinky`'s `_defineActor`, which every real
`DEFINE_ACTOR(...)` call runs, stamps the table's identity *and* calls a
real engine native, `createActor(name, actor, actor?.default_costume)`,
right there in the middle of defining it) — this is that same act, just
split so only the raw-heap-access half stays in Elm; everything else
`_defineActor` does (the shared `base_actor` merge, the default hotspot,
calling `init`) is `define_actor`'s own Zak body instead.

Leading-underscore name matches this codebase's own documented
"semi-private" identifier convention (`Zak/Lexer.elm`'s identifier doc:
"a leading `_` marks a 'semi-private' name by convention, e.g.
`_soundid`") — callable directly, but not meant as a public
`Actor.*`-style native; `define_actor` is the real entry point.
-}
createActor : State -> List Value -> Result RuntimeError ( Value, State )
createActor state args =
    case args of
        [ VString name, (VTable id) as table ] ->
            let
                fields =
                    Dict.get id state.heap |> Maybe.withDefault Dict.empty

                stateWithId =
                    { state | heap = Dict.insert id (Dict.insert "_id" (VString name) fields) state.heap }
            in
            Ok
                ( table
                , Actor.pushEffect "create_actor" [ VString name, table ] (bindGlobal name table stateWithId)
                )

        [ VString _, other ] ->
            Err (TypeError { expected = "a table", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| Binds `name -> value` directly into the shared world frame
(`state.globalFrameId`, stamped once by `Zak.Interpreter.initialWorld`) --
the one thing `define_actor`/`define_scene` need that ordinary Zak `let`
can't give them once their own call is nested inside another function
(e.g. `Boot.zak`'s own `defineHero`, called from `main()`): `let` is
properly, lexically scoped in Zak by design (unlike Squirrel's own `<-`
root-table-always quirk `DEFINE_ACTOR`'s real macro expansion relies on)
-- a `let` inside a function body binds locally to that call, not
globally. Mirrors Squirrel's own behavior for these two natives
specifically (each defines an inherently named, cross-file-referenceable
game entity), without changing plain `let`'s own correct lexical scoping
anywhere else. Deliberately *not* extended to `define_object` — room
objects stay reachable only as a dotted field on their owning scene
(`Diner.hotDog1`), never promoted to a bare global (a separate, already-
settled decision; see `_register_global`'s own doc for the real-Dinky
evidence).
-}
bindGlobal : String -> Value -> State -> State
bindGlobal name value state =
    { state | heap = Dict.update state.globalFrameId (Maybe.map (Dict.insert name value)) state.heap }


{-| `_register_global(name, value)` — `define_scene`'s own equivalent of
what `_create_actor` does for actors, minus the parts that don't apply:
no `_id` stamp (`define_scene`'s own Zak body already does that itself,
directly), and no `create_actor`-style effect (a scene isn't *created*
this way at all — `Diner`/`AStreet`/`MainStreet` already exist as real
`Scene` records, loaded from JSON, before any Zak code ever runs; this
only ever needs to make an already-existing table's own name resolvable
as a global). Named generically, not `_register_scene`: kept reusable in
case a future `define_*`-style native needs the identical capability --
`define_object` doesn't, and won't call it (see `bindGlobal`'s own doc).
-}
registerGlobal : State -> List Value -> Result RuntimeError ( Value, State )
registerGlobal state args =
    case args of
        [ VString name, (VTable _) as table ] ->
            Ok ( table, bindGlobal name table state )

        [ VString _, other ] ->
            Err (TypeError { expected = "a table", got = other })

        [ other, _ ] ->
            Err (TypeError { expected = "String", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })
