# Engine Implementation

This document covers the bridge between **Zak** (the language — see `design/Zak Language Implementation.md`, and its stdlib in `design/Zak Built-in Functions.md`) and the actual **game engine**: how a Zak script adds a room or actor to a running game, how the two sides communicate, and how game content gets loaded into the browser. Everything here is game-specific, not part of the language proper — the same boundary `Zak Language Implementation.md` itself draws at the top: "Game-specific concepts... are not part of the language proper."

This is a working design log, not a finished spec — it records rationale and decisions as they're made, distinguishing settled points from open ones, the same way the language docs do.

# Design goals

* Keep the API between boundaries small enough
* Do not scatter Elm code around modules if there isn't a clear division of labour among them 

## Where new code lives

Three different kinds of things, three different places:

- **Zak, the language + its game-agnostic stdlib** — `src/Zak/*` (`Zak.Interpreter`, `Zak.Parser`, `Zak.Runtime` — the shared value/state model `Zak.Interpreter` and the native-providing modules below all build on — `Zak.Math`, `Zak.Array`/`Zak.Record` inside `Zak.Interpreter` itself, `Zak.String`, `Zak.Globals`). Knows nothing about rooms, actors, or verbs.
- **This game's own natives and loading code** — Elm modules in **`src/Engine/`** (created; `Engine.Natives`, `Engine.Load` exist so far), kept separate from the existing top-level `src/Actor.elm`/`src/Room.elm`/`src/Engine.elm` so those stay available for comparison during the transition rather than being edited in place from the start. Turned out these modules barely need to import `Engine`/`Actor`/`Room`/`WorldChange` at all — see `define_scene` / `define_actor` below for why.
- **Zak source files** (game *content* — `Boot.zak`, `Bank.zak`, one file per room, etc.) — a separate **`src/Game/`** folder. These are data, not Elm code; they get fetched as text at runtime, not compiled.

## Geometry vs. behavior: keeping DeloresDev's split

DeloresDev itself splits a room's *geometry* (`.wimpy` — background, bounds, `objects[]` with `pos`/`hotspot`/`animations`, `walkboxes[]`) from its *behavior* (`.dinky` — `enter`/`exit`, per-object verbs). We're keeping that split rather than folding it into Zak: geometry stays a separate JSON asset (a near-direct port of the `.wimpy` format — already fairly JSON-shaped, per `design/DeloresDev Engine Overview.md`'s own "Notes toward a web port"), and Zak's `define_scene` only ever supplies behavior, matching how `Room` in `Engine.elm` already looks (`enter`/`exit : ActorId -> List WorldChange`, no geometry fields Zak would need to populate).

## `define_scene` / `define_actor`

(`define_scene` was originally sketched as `define_room` below — renamed to match the `Room` → `Scene` generalization `Engine.Scene` already uses; DeloresDev's own `DEFINE_ROOM` is still the right thing to compare it against.)

Proposed signatures, matching the shape `design/Overview.md` already committed to for `define_actor`:

```
define_scene(name, record)
define_actor(name, record)
```

Both take a `String` name (mapping directly onto `RoomId`/`ActorId`, both plain `String` in `Engine.elm` — `Engine.Scene`'s own `SceneId`, if it ever needs one distinct from `RoomId`, isn't decided yet either) and a Zak record describing behavior — `enter`/`exit` for scenes, verbs/hooks for actors, nested `define_object(...)` calls for a scene's own objects.

**Nesting vs. the runtime model.** DeloresDev nests an object's definition inside its owning room's own literal (`wallClock = DEFINE_OBJECT({...})` sitting inside `DEFINE_ROOM`'s table). The actual Elm model has no such nesting — `actors : Dict ActorId Actor` is one flat dictionary (`Main.elm`), with each actor pointing back at its room via `roomId : Maybe RoomId`. Decision: keep the nested literal for *authoring* (it reads naturally, and `design/Bank.zak` already assumes it) — `define_scene` flattens each nested object into its own `Dict` entry at registration time, setting `roomId` to the scene's own name. **Not implemented yet — `define_scene` is currently a stub** (see below): it does no flattening at all, a nested `define_object(...)`-shaped field just stays a plain nested field on the returned record, untouched. Good enough to load a scene's own top-level fields (`enter`/`exit`, whatever else) and to have something real to design the flattening step against; `define_object` itself doesn't exist yet either.

**`define_actor` needed no `pendingChanges`/`WorldChange` at all — that whole mechanism turned out to belong to a different, later problem.** The original plan (give Zak's `State` a `pendingChanges : List WorldChange` field, have every game-native append to it, read it back out after running a verb) was designed for *verb handlers* — `walk_to`/`say_line`/`object_state` calls made *during play*, when a verb actually fires. `define_actor` isn't that: per `design/Overview.md`'s own restriction, it's "only valid in a world/actor-definition context... not callable from a runtime verb script" — a *loading-time* registration call, with nothing to communicate to a live, already-running game at all. Its only job is to normalize a Zak record into something the Elm-side loader can read back out later — which needs no channel to the outside world, no `Actor`/`Engine`/`Room` import, and critically, no accumulator anywhere: `Zak.Runtime.State` is deliberately game-agnostic (nothing game-specific belongs in it — the same reasoning that kept `Zak.Stdlib`, since removed, from being "about game stuff"), so a native accumulating game data inside it isn't an option without breaking that boundary. Instead:

- **`define_actor(name, record)` is `src/Engine/Natives.elm`'s `natives`, one `NativeZakExpr`** — literally `function(name, record): record.id = name return record end`, no native (Elm) code at all. `design/Overview.md`'s own committed example (`define_actor("Taylor", { health = 100, talk_to = function(self): ... end })`) doesn't touch verb-scanning or anything else that would need heap access from Elm — it's fully expressible in Zak itself, the same way `Math.abs` is. **`define_scene` is currently the exact same `NativeZakExpr`, verbatim** — same stamp-`id`-and-return-unchanged behavior, no flattening. It happens to already do the right thing for a scene's own top-level fields; it's specifically the nested-object case that's still unhandled.
- **"Registering" something happens outside script execution entirely**, matching how `Boot.zak`'s own `return { master_verb_list = ..., scripts = ... }` manifest already works: a script's own top-level `return` carries what it defined back out, and the Elm-side loader driving `runIncremental` reads it from the final `( Value, State )` pair — walking `state.heap` from the returned `VRecord`'s id — after the script has already finished. `Engine.Load.readField`/`actorId` do exactly this today for actors, needing only `Zak.Runtime`'s already-public `State`/`Value`/`Heap`, no `Zak.Interpreter` import either; nothing scene-specific has been written in `Engine.Load` yet.
- **Not a full `Engine.ActorDef` yet.** A real `ActorDef` (`Engine.elm:136-142`) needs `atlas`/`sprites`/`icon` — visual assets a Zak script never supplies, per "Geometry vs. behavior" above. Turning a harvested `Value` into a complete `ActorDef` means merging it with a separately-loaded geometry asset by id, which doesn't exist yet (a whole other piece of work: loading/parsing that asset at all). `Engine.Load` currently only reads the behavior half back out. The same is true of `define_scene`'s output against `Engine.Scene` — merging by id isn't built either.

**Status: `define_actor` and `define_scene` both implemented and tested** (`Test.Engine.Natives` covers both; `Test.Engine.Load`'s round-trip test is actor-specific so far). `define_scene` is a stub — no object-flattening, no `Engine.Scene` merge. `define_object`, the geometry merge (for both actors and scenes), and `pendingChanges` (now understood to be verb-execution-only) remain undesigned/unimplemented.

## Verbs

Per-object contextual verbs (right-click menu of *available* verbs, left-click fires one default), verified against DeloresDev's actual source (`Scripts/Helpers/VerbHelpers.dinky`, `Scripts/Defines.dinky`), not just its docs.

**How DeloresDev does it:**
- `ROOT(master_verb_list)` (`VerbHelpers.dinky:12-70`) is a fixed, global, *ordered* list of every verb name in the game — used only to order the popup menu, never to decide availability.
- Availability is pure structural presence: `VERB(kick){...}` compiles to `object.verb_kick <- function...`; `registerVerbs(object)` scans the object's own fields for a `verb_*` pattern and caches the result (`_known_verbs`).
- `door_verbs` is a one-time, construction-time convenience, not a persistent capability flag consulted later — confirmed via the real engine source (`gamesystem_callbacks.html`'s `_initObject`): *"It also sets up door verbs if object.door_verbs is set and then registers all verbs found in the object."* Two steps, in that order: if `door_verbs` is set, the engine first **injects** the standard door verb handlers (walk-through/open/close) onto the object; *then*, regardless of where they came from, it runs the same uniform structural-presence scan every object goes through. Once expanded, a `door_verbs` object is indistinguishable from one with `VERB(open)`/`VERB(close)` hand-written — there's nothing left to check at interaction time that isn't already "does this verb field exist." (This was checked specifically because it looked like it might be a scumm-8-style `class_door` capability flag — it isn't one; see the object-kind/capability discussion this informs, not yet written up here.)
- `VERB_OK(x)` is a separate, dynamic, per-call gate on top (`okverb_X`, checked at popup-build time; absent = always available).
- `default_verb` (left-click) is required to be a member of the object's own `_known_verbs`, with an auto-pick priority order if unset. Note: the real source's left-click dispatch (`UIHelpers.dinky:159-162`) calls the default verb directly, *bypassing* the `VERB_OK` check the right-click menu applies — an asymmetry in the original, not necessarily something to replicate. **Open point**, not decided either way yet.
- Menu building: iterate the master list in order, keep a verb if the object structurally has it *and* (for the menu path only) it passes `VERB_OK`.
- Confirmed genuinely contextual with real examples: a fire hydrant (`loosen`/`tighten`/`smell`/`fill`), a radio (`lookat`/`empty`/`dance`, the last gated by `VERB_OK` on room state), an actor with one conditionally-gated verb — three different sets, not a shared global menu.

**Zak's version, simplified (decided):**
- No `VERB_OK` gate for now — a `verb_X` field present on a Zak record means that verb is unconditionally available. Nothing dynamic, nothing re-checked per call.
- **Revised, now that `define_actor` is actually built: availability scanning doesn't need native (Elm) code at all, for `Engine.Verb`'s current fixed 8 variants.** The original plan assumed only Elm-side code could enumerate a record's own field names (no `Record.keys` in Zak); but checking *presence of a known, fixed name* — `Record.member?("verb_lookat", record)` and so on, one call per one of the 8 known verbs — needs no enumeration at all, and is expressible in pure Zak. `Record.keys`-style true enumeration would only be needed to support genuinely *open-ended*, game-defined verb names — see the `Engine.Verb` gap below, which is the actual blocker for that, not the availability check itself.
- `default_verb` stays a plain string field (`default_verb = "lookat"`), still expected to name one of the object's own present verbs.
- The master list lives Zak-side (decided over a hand-written Elm list, matching DeloresDev's own choice to keep it in script-land rather than engine code) — see "World loading" below for how the engine actually obtains it.
- Display-text mapping (DeloresDev's separate `master_verb_names`, id → label) hasn't been brought into the design yet — **open point**, deliberately deferred, not blocking anything decided so far.

**Two new gaps found while actually implementing `define_actor` against `design/Bank.zak`'s real content, not designed around yet:**
- **`Engine.Verb` (`Engine.elm:204-212`) is a closed, 8-variant custom type** (`Walk | Look | Use | UseWith | Talk | PickUp | Open | Close`), not an open set of names. `design/Bank.zak`'s own content already needs custom, game-specific verbs beyond those 8 — `phone`'s `verb_dial`, `trashcan`'s `verb_kick` — which have no `Verb` variant to map onto at all. Referenced in 45 places across 6 files (`Actor.elm`, `Engine.elm`, `Editor.elm`, `Main.elm`, `SaveGame.elm`, `Verb.elm`) — opening it to arbitrary verb names is a real, separate change, not attempted as part of `define_actor`.
- **Naming inconsistency**: `design/Bank.zak` names verb fields `verb_lookat`/`verb_dial`/`verb_kick`; `design/Overview.md`'s own committed `define_actor` example uses `talk_to` (no `verb_` prefix at all). Neither has been reconciled with the other — `define_actor` itself doesn't take a side, since it does no verb-specific inspection of any kind.

## World loading

DeloresDev loads script files via native filesystem access (`addfolder`/`import` in `Boot.dinky`) — not available in a browser. Two separate questions, resolved together:

**1. Zak itself has no way to run a second script against an already-running world yet.** `Zak.Interpreter.run` always starts from `initialState` — fresh heap, fresh globals, on every call. Two independent `run` calls for, say, `Bank.zak` and `MainStreet.zak` would leave `Bank`/`MainStreet` invisible to each other, breaking exactly the kind of deferred cross-room reference `design/Bank.zak` already relies on (`to_door = function(): return MainStreet.bank_door end` — only resolves at *call* time, but still needs `MainStreet` to be a valid global name by then).

Added: `Zak.Interpreter.initialWorld : Dict String NativeValue -> ( Env, State )` and `Zak.Interpreter.runIncremental : Env -> State -> String -> Result Error ( Value, State )`, threading one persistent `State` *and* one persistent top-level `Env` through every loaded file. The precise part: `Zak.Interpreter.run` calls `execBlock globalEnv state program`, and `execBlock` always allocates a *fresh* child frame per call — reusing `state` alone across multiple `run`-shaped calls would still isolate each file's globals from every other's, since each would get its own new frame. `initialWorld` allocates the "world" frame once; `runIncremental` runs each subsequently-loaded script's top-level statements *into that same frame* (`execStatements`, not `execBlock`) — so `Bank`, `MainStreet`, and everything else accumulate into one shared global scope across the whole loading process, the way a single file's own top-level `let`s already do today. A `let` for a name an earlier file already defined is `AlreadyDefined`, the same rule one file's own redeclared `let` already hits, just extended to the whole loaded world.

Both live in `Zak.Interpreter` only — there is no separate stdlib module to keep in sync. `initialWorld` carries the same guarantee `run` does: `Array`/`Record` (unconditional everywhere) plus `Math`/`String`/`print`/`type` (`Zak.Interpreter` seeds these itself, automatically, for any entry point meant to run a real program — see that module's own doc), merged with whatever `natives` the caller passes in. `runIncremental` itself never reseeds natives — it just runs each subsequent file's statements into the frame `initialWorld` already seeded — so seeding `initialWorld` fully is what makes the whole loaded world carry the guarantee, not something `runIncremental` needs to repeat.

**Status: implemented and tested** (`Test.Zak.Interpreter`'s `runIncremental` suite) — including the specific case this exists for: a closure created by one script resolving a name only defined by a later one, once actually called.

**2. Web loading strategy.** Fetch every script's source text concurrently (`Http.get` fan-out, or `Task.sequence` over `Http.task`), but *interpret* them sequentially against the shared state as each arrives — there's no real concurrency in running Elm values against each other regardless of fetch timing. Load order doesn't need to be dependency-sorted: because cross-room references are already deferred closures (see `to_door` above), nothing breaks if one file finishes interpreting before another does. The one real requirement is that *all* scripts finish loading and running before the player can start actually playing — before anything tries to *call* one of those deferred closures for real.

**3. Discovering what to fetch, with no filesystem to list.** Folded into the same mechanism already designed for the verb list: `Boot.zak` is fetched first (the one genuinely sequential dependency) and run to completion; its `return` value carries both the verb-ordering list *and* the manifest of further files to load —

```
return { master_verb_list = [...], scripts = ["Bank.zak", "MainStreet.zak", ...] }
```

— so content (`Boot.zak`) still declares what to load, matching DeloresDev's own script-declared-loading philosophy, without the engine needing a hardcoded file list or real directory access. This reuses `Zak.Interpreter.run`'s existing single-return-value channel; no new interpreter API needed for this part specifically (only for `runIncremental` above, which every subsequent file needs regardless of how it was discovered).

## Open points

* Does the left-click/default-verb path bypass `VERB_OK` the same way DeloresDev's real implementation does, once `VERB_OK` comes back? (Currently moot — `VERB_OK` itself is deferred.)
* `VERB_OK` itself: deferred, not designed. Structural presence is the whole availability story for now.
* Verb display-text mapping (DeloresDev's `master_verb_names`): not yet brought into the design.
* `Actor`'s existing extension points (`tags : Set String`, `links : Dict String ActorId`, `stats : Dict String Int`) are each typed to one fixed shape — nowhere for DeloresDev-style freeform metadata (`bad_story`, `for_story`, `photo_name`) to land without either enumerating each field explicitly or adding something like `custom : Dict String Zak.Runtime.Value` to `Actor`. Not decided.
* No sound-trigger/`init`/`endYack`-style lifecycle hooks exist on the Elm `Script` type at all yet — an engine-side gap, not a Zak one.
* `pendingChanges` (the `State` field bridging imperative Zak calls to `List WorldChange`) is still designed, not implemented — but now understood to only ever be needed for *verb execution during play*, not for `define_actor`/registration (see "`define_actor` needed no `pendingChanges`/`WorldChange` at all" above). Not exercised against a real verb call yet.
* `Engine.Verb`'s closed 8-variant type doesn't support the custom, game-specific verbs (`verb_dial`, `verb_kick`, ...) `design/Bank.zak`'s own real content already needs. Found while implementing `define_actor`; not designed.
* `verb_lookat`/`talk_to` naming: `design/Bank.zak` and `design/Overview.md`'s own `define_actor` example disagree on the convention. Not reconciled.
* `define_scene`'s object-flattening, and `define_object` itself: not designed beyond the sketch above (nesting/flattening), not implemented — `define_scene` today is a stub, identical to `define_actor`.
* Merging a `define_actor`-returned behavior definition with a separately-loaded geometry asset into a real `Engine.ActorDef` (`atlas`/`sprites`/`icon`): the geometry-loading half doesn't exist yet, so this merge can't be built either. `Engine.Load` currently only reads the behavior half back out.
