# Engine Implementation

This document covers the bridge between **Zak** (the language — see `design/Zak Language Implementation.md`, and its stdlib in `design/Zak Built-in Functions.md`) and the actual **game engine**: how a Zak script adds a room or actor to a running game, how the two sides communicate, and how game content gets loaded into the browser. Everything here is game-specific, not part of the language proper — the same boundary `Zak Language Implementation.md` itself draws at the top: "Game-specific concepts... are not part of the language proper."

This is a working design log, not a finished spec — it records rationale and decisions as they're made, distinguishing settled points from open ones, the same way the language docs do.

# Design goals

* Keep the API between boundaries small enough
* Do not scatter Elm code around modules if there isn't a clear division of labour among them 

## Where new code lives

Three different kinds of things, three different places:

- **Zak, the language + its game-agnostic stdlib** — `src/Zak/*` (`Zak.Interpreter`, `Zak.Parser`, `Zak.Stdlib`, `Zak.Math`, `Zak.Array`/`Zak.Record` inside `Zak.Interpreter` itself, `Zak.String`, `Zak.Globals`). Knows nothing about rooms, actors, or verbs.
- **This game's own natives** (`define_room`, `define_actor`, and everything else that needs to import `Engine`/`Actor`/`Room`/`WorldChange`) — new Elm modules, going into a new **`src/Engine/`** folder, kept separate from the existing top-level `src/Actor.elm`/`src/Room.elm`/`src/Engine.elm` so those stay available for comparison during the transition rather than being edited in place from the start.
- **Zak source files** (game *content* — `Boot.zak`, `Bank.zak`, one file per room, etc.) — a separate **`src/Game/`** folder. These are data, not Elm code; they get fetched as text at runtime, not compiled.

## Geometry vs. behavior: keeping DeloresDev's split

DeloresDev itself splits a room's *geometry* (`.wimpy` — background, bounds, `objects[]` with `pos`/`hotspot`/`animations`, `walkboxes[]`) from its *behavior* (`.dinky` — `enter`/`exit`, per-object verbs). We're keeping that split rather than folding it into Zak: geometry stays a separate JSON asset (a near-direct port of the `.wimpy` format — already fairly JSON-shaped, per `design/DeloresDev Engine Overview.md`'s own "Notes toward a web port"), and Zak's `define_room` only ever supplies behavior, matching how `Room` in `Engine.elm` already looks (`enter`/`exit : ActorId -> List WorldChange`, no geometry fields Zak would need to populate).

## `define_room` / `define_actor`

Proposed signatures, matching the shape `design/Overview.md` already committed to for `define_actor`:

```
define_room(name, record)
define_actor(name, record)
```

Both take a `String` name (mapping directly onto `RoomId`/`ActorId`, both plain `String` in `Engine.elm`) and a Zak record describing behavior — `enter`/`exit` for rooms, verbs/hooks for actors, nested `define_object(...)` calls for a room's own objects.

**Nesting vs. the runtime model.** DeloresDev nests an object's definition inside its owning room's own literal (`wallClock = DEFINE_OBJECT({...})` sitting inside `DEFINE_ROOM`'s table). The actual Elm model has no such nesting — `actors : Dict ActorId Actor` is one flat dictionary (`Main.elm`), with each actor pointing back at its room via `roomId : Maybe RoomId`. Decision: keep the nested literal for *authoring* (it reads naturally, and `design/Bank.zak` already assumes it) — `define_room` flattens each nested object into its own `Dict` entry at registration time, setting `roomId` to the room's own name.

**Bridging imperative Zak calls to Elm's declarative verb handlers.** Every existing Elm verb handler (`Script`'s 8 — now open-ended, see below — slots) *returns* a `List WorldChange` rather than performing a side effect directly. Zak's natural style, confirmed by writing `design/Bank.zak` for real, is imperative: `say_line(...)`, `object_state(...)` read as direct calls. Decision: give Zak's `State` a new field, `pendingChanges : List WorldChange`, and implement every game-native function as something that appends one `WorldChange` to it and returns `( VNil, state1 )`. The Elm-side wrapper that turns a Zak `verb_lookat` function into a callable handler runs it through the interpreter, then reads `state.pendingChanges` back out as its own `List WorldChange` result — exactly what the existing hand-written Elm handlers already produce, just accumulated one native call at a time instead of built as one expression. This is also the concrete resolution to the "native functions have no channel to the outside world" gap flagged repeatedly while designing `print` (see `Zak Built-in Functions.md`'s "Global functions" section) — not solved there, solved here, by an actual integration point rather than speculatively.

**Status: designed, not yet implemented or prototyped.** The `pendingChanges` mechanism in particular hasn't been built or tested against a real verb call yet.

## Verbs

Per-object contextual verbs (right-click menu of *available* verbs, left-click fires one default), verified against DeloresDev's actual source (`Scripts/Helpers/VerbHelpers.dinky`, `Scripts/Defines.dinky`), not just its docs.

**How DeloresDev does it:**
- `ROOT(master_verb_list)` (`VerbHelpers.dinky:12-70`) is a fixed, global, *ordered* list of every verb name in the game — used only to order the popup menu, never to decide availability.
- Availability is pure structural presence: `VERB(kick){...}` compiles to `object.verb_kick <- function...`; `registerVerbs(object)` scans the object's own fields for a `verb_*` pattern and caches the result (`_known_verbs`).
- `VERB_OK(x)` is a separate, dynamic, per-call gate on top (`okverb_X`, checked at popup-build time; absent = always available).
- `default_verb` (left-click) is required to be a member of the object's own `_known_verbs`, with an auto-pick priority order if unset. Note: the real source's left-click dispatch (`UIHelpers.dinky:159-162`) calls the default verb directly, *bypassing* the `VERB_OK` check the right-click menu applies — an asymmetry in the original, not necessarily something to replicate. **Open point**, not decided either way yet.
- Menu building: iterate the master list in order, keep a verb if the object structurally has it *and* (for the menu path only) it passes `VERB_OK`.
- Confirmed genuinely contextual with real examples: a fire hydrant (`loosen`/`tighten`/`smell`/`fill`), a radio (`lookat`/`empty`/`dance`, the last gated by `VERB_OK` on room state), an actor with one conditionally-gated verb — three different sets, not a shared global menu.

**Zak's version, simplified (decided):**
- No `VERB_OK` gate for now — a `verb_X` field present on a Zak record means that verb is unconditionally available. Nothing dynamic, nothing re-checked per call.
- Availability scanning doesn't need to be Zak-visible at all: `define_actor`'s own native implementation reads the record's underlying `Dict String Value` directly (it already has heap access) and filters keys for a `verb_` prefix — no new Zak-level reflection function (e.g. a hypothetical `Record.keys`) required for this.
- `default_verb` stays a plain string field (`default_verb = "lookat"`), still expected to name one of the object's own present verbs.
- The master list lives Zak-side (decided over a hand-written Elm list, matching DeloresDev's own choice to keep it in script-land rather than engine code) — see "World loading" below for how the engine actually obtains it.
- Display-text mapping (DeloresDev's separate `master_verb_names`, id → label) hasn't been brought into the design yet — **open point**, deliberately deferred, not blocking anything decided so far.

## World loading

DeloresDev loads script files via native filesystem access (`addfolder`/`import` in `Boot.dinky`) — not available in a browser. Two separate questions, resolved together:

**1. Zak itself has no way to run a second script against an already-running world yet.** `Zak.Interpreter.run` always starts from `initialState` — fresh heap, fresh globals, on every call. Two independent `run` calls for, say, `Bank.zak` and `MainStreet.zak` would leave `Bank`/`MainStreet` invisible to each other, breaking exactly the kind of deferred cross-room reference `design/Bank.zak` already relies on (`to_door = function(): return MainStreet.bank_door end` — only resolves at *call* time, but still needs `MainStreet` to be a valid global name by then).

Added: `Zak.Interpreter.initialWorld : Dict String NativeValue -> ( Env, State )` and `Zak.Interpreter.runIncremental : Env -> State -> String -> Result Error ( Value, State )`, threading one persistent `State` *and* one persistent top-level `Env` through every loaded file. The precise part: `Zak.Interpreter.run` calls `execBlock globalEnv state program`, and `execBlock` always allocates a *fresh* child frame per call — reusing `state` alone across multiple `run`-shaped calls would still isolate each file's globals from every other's, since each would get its own new frame. `initialWorld` allocates the "world" frame once; `runIncremental` runs each subsequently-loaded script's top-level statements *into that same frame* (`execStatements`, not `execBlock`) — so `Bank`, `MainStreet`, and everything else accumulate into one shared global scope across the whole loading process, the way a single file's own top-level `let`s already do today. A `let` for a name an earlier file already defined is `AlreadyDefined`, the same rule one file's own redeclared `let` already hits, just extended to the whole loaded world.

Both live in `Zak.Interpreter` only, same guarantee level as `run`/`runExpr` there — `Array`/`Record` and whatever `natives` the caller passes to `initialWorld`, nothing more. `Zak.Stdlib` doesn't yet mirror `initialWorld`/`runIncremental` the way it mirrors `run`/`runExpr`, so a caller that wants `Math`/`String`/`print`/`type` available across an incrementally-loaded world currently has to pass `Zak.Stdlib.natives` in by hand as `initialWorld`'s `natives` argument — adding real `Zak.Stdlib.initialWorld`/`runIncremental` wrappers is a small, deliberately deferred follow-up (see "Open points" below), not done as part of this change.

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
* `Actor`'s existing extension points (`tags : Set String`, `links : Dict String ActorId`, `stats : Dict String Int`) are each typed to one fixed shape — nowhere for DeloresDev-style freeform metadata (`bad_story`, `for_story`, `photo_name`) to land without either enumerating each field explicitly or adding something like `custom : Dict String Zak.Value` to `Actor`. Not decided.
* No sound-trigger/`init`/`endYack`-style lifecycle hooks exist on the Elm `Script` type at all yet — an engine-side gap, not a Zak one.
* `pendingChanges` (the `State` field bridging imperative Zak calls to `List WorldChange`) is designed above but not yet implemented or exercised against a real verb call.
* `Zak.Stdlib.initialWorld`/`runIncremental` — thin wrappers mirroring `Zak.Stdlib.run`/`runExpr`, so a caller loading a world incrementally gets `Math`/`String`/`print`/`type` guaranteed the same way `Zak.Stdlib.run` already guarantees them for a single script. Not yet added.
