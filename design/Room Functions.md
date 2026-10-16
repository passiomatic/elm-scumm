# Room functions: DeloresDev's real API, ranked by actual use

Same exercise as `design/Actor Functions.md`, one page over: catalog DeloresDev's real room API, then rank it by actual use in the shipped game before guessing what Zak needs first.

## Source and method

The catalog is DeloresDev's own `room_functions.html`. Usage counts are over every real `.dinky` file in the source game, matching each function name immediately followed by `(`, with `/* ... */` and `//` comments stripped first (see the note below on why that matters).

**Correction to this page's own earlier count: the real corpus is 45 `.dinky` files, not 49.** Re-run directly (`find . -iname "*.dinky" | wc -l` under `DeloresDev/Scripts`) while refreshing this page — the "49 files" figure was already quoted in a few other places in this repo (`../elm-zak/src/Zak/Thread.elm`'s own doc, `design/Dinky Findings.md`) and should be treated as off by 4 wherever it appears. Doesn't change any conclusion (`breaktime` is still overwhelmingly more common than `breakhere` either way), just a factual correction worth having right.

Re-counting also shifted two numbers slightly from this page's first pass: `defineRoom` 24 (was 23), `enterRoom` 9 (was 8) — small enough not to change any ranking, but the table below uses the freshly re-verified counts.

## The `addTrigger`/`enableTrigger` finding

Worth stating plainly, since it changes how the low counts below should be read: room scripts almost never call `addTrigger` directly. Checking where the one real call in the whole corpus actually lives (`SystemHelpers.dinky`'s own `_enterObject` helper) shows the engine wires triggers up *automatically* — any object with a `trigger`/`triggerEnter`/`triggerLeave` **field** defined on its own table gets `addTrigger`+`enableTrigger` called for it on room entry, with no explicit call needed from the room's own script at all. `enableTrigger`'s 9 explicit calls are the *exception* case — dynamically toggling an already-registered trigger on/off mid-scene (`BookStore.dinky`'s ladder, for one) — not the normal way a trigger gets created. This is the same shape as `createActor`'s low count in the actor-functions page: a primitive that's rarely *called* because the common case is declared data (a table field) that something else consumes automatically, not a frequency signal about how important the underlying mechanism is.

## Table

Zak counterpart column: illustrative only, same caveat `Actor Functions.md` already states for its own equivalents — final names/signatures/namespace are still to be decided at implementation time. Namespaced under `Scene`, not `Room`, matching the already-established `Room`→`Scene` terminology switch (`define_scene`, not `define_room`, is the real, shipped precedent). `define_scene` itself stays a bare global, matching `define_actor`'s own precedent (both are one-time definition calls, not namespaced under the thing they define). A `pos` argument becomes plain `x, y` numbers throughout, matching `Actor.walk_to(actor, x, y)`'s own real, shipped calling convention rather than a `{x=..,y=..}` table — Zak has no evidence yet of returning more than one value from a native, so a function that *returns* a point (`to_screen`/`to_room`) is the one place a `{ x = ..., y = ... }` table return is proposed instead.

| Function | Description | Dinky uses | Zak counterpart |
|---|---|---|---|
| `defineRoom(table)` | Defines a room using `table` as its code; adds `_id`/`_key` to it. | **24** | `define_scene(name, table)` — **already real, shipped** |
| `roomLightEnable(id, state)` | Enables or disables a room light. | 12 | `Scene.enable_light(scene, id, on)` — **shipped**; the scene is always named, as for `set_ambient_light` (`design/Lighting.md`, "Turning lights on and off") |
| `walkboxHidden(name, state)` | Sets a walkbox's hidden state; returns the count of walkboxes affected. | 11 | `Scene.walkbox_hidden(name, state)` |
| `enableTrigger(trigger_id, state)` | Enables/disables a trigger — the runtime on/off toggle, not initial registration (see finding above). | 9 | `Scene.enable_trigger(id, state)` |
| `enterRoom(room\|object[,door])` | Enters a new room; an `object` argument uses its own room, a `door` argument positions the camera there. | 9 | `Scene.enter(destination[, door])` — moves `heroId` implicitly, matching the real API's own "no explicit actor argument" shape and this engine's existing single-hero simplification |
| `ambientLight([room,]color)` | Sets the ambient light for a room. | 6 | `Scene.set_ambient_light(scene, color)` — **shipped**; the scene is always named (`design/Lighting.md`, "The fluorescent flicker") |
| `roomLayer(room, layer, state)` | Shows or hides a room layer. | 5 | `Scene.set_layer_visible(scene, layer, visible)` — **shipped**; `layer` is the layer's number in the scene's file (`zOrder`, DeloresDev's `zsort`), as in DeloresDev and TWP; a number the scene has no layer for logs a warning |
| `roomToScreen(point)` | Room coordinates → screen coordinates. | 4 | `Scene.to_screen(x, y)` → `{ x = ..., y = ... }` |
| `findRoom(name\|id\|room)` | Returns a room from its name, id, or table. | 3 | `Scene.find(name)` |
| `roomSize(room)` | Returns a room's size, based on its image size. | 3 | `Scene.size(scene)` → `{ x = ..., y = ... }` |
| `screenToRoom(point)` | Screen coordinates → room coordinates. | 3 | `Scene.to_room(x, y)` → `{ x = ..., y = ... }` |
| `addTrigger(trigger, func)` | Registers a trigger, returning its id — almost always called by the engine's own `_enterObject`, not by room scripts directly (see finding above). | 1 | not really a function call in practice (see finding above) — the real counterpart is a `trigger`/`trigger_enter`/`trigger_leave` **table field** on a `define_object`, wired up automatically the same way `_enterObject` already does; `Scene.add_trigger(fn)` would only exist for the rare explicit-registration case |
| `findObjectAt(pos)` | Returns a touchable object at room coordinates. | 1 | `Scene.object_at(x, y)` |
| `findActorObjectAt(pos)` | Returns a touchable actor *or* object at room coordinates (actors take priority; never returns `selectedActor`). | 1 | `Scene.actor_object_at(x, y)` — the actor/object split is real-API-only here; `Engine.Actor.findAt` already unifies both into one `Actor` type, so this and the two rows below may just collapse into one native |
| `clampInWalkbox(pos[,pos2])` | Finds a point clamped inside the room's walkboxes. | 1 | `Scene.clamp_in_walkbox(x, y[, x2, y2])` → `{ x = ..., y = ... }` |
| `removeTrigger(object\|id)` | Removes a trigger from the room. | 0 | `Scene.remove_trigger(id)` |
| `findActorAt(pos)` | Returns a touchable actor at room coordinates. | 0 | `Scene.actor_at(x, y)` — see `findActorObjectAt`'s own note on likely collapsing these |
| `roomLightPosition(id, pos\|object)` | Sets a room light's position. | 0 | `Scene.light_position(id, x, y)` |

`currentRoom` (the global variable, not a function in the source doc): **41 uses**, more than every function above except `defineRoom` — see below. Zak counterpart: not a function at all, a bare global (`current_scene`), refreshed once per tick the same way `Actor.refreshLiveState` already stamps live `_x`/`_y`/`_is_walking` fields onto every actor's own table — the same mechanism, generalized to one scene-level value instead of per-actor ones.

## Current engine status, function by function (checked directly against `src/`, not assumed)

This page's first pass ranked by raw usage alone, on the assumption "nothing here is implemented in Zak yet." That's no longer true — cross-checking today shows several of these already have their hard engine-side mechanism built, just not wired up to a callable Zak native, while a couple are blocked on a genuinely missing subsystem. That distinction matters more than the raw count for deciding what to build next.

### Already built — just needs a thin Zak-native wrapper (cheap)

- **`defineRoom`** — **done.** `Engine.Natives`' `define_scene` *is* this (renamed to match the `Room`→`Scene` terminology switch — see that module's own doc). No longer a gap at all; drop it from any future build-order list.
- **`enterRoom`** — the hard part (finding the target scene, positioning the camera off a door, loading its assets) is real, working engine code: `Main.elm`'s `ChangeRoom` `WorldChange` handler (`Main.elm:~1202`), already exercised by `World.elm`'s own boot sequence (`ChangeRoom Actor.heroId "MainStreetDoor"`). What's missing is only the Zak-facing native — nothing in `Engine.Actor`/`Engine.Natives` constructs a `ChangeRoom` from script code today, so a `.zak` room/door script still can't actually switch rooms itself. Cheap: wrap the existing mechanism.
- **`roomToScreen` / `screenToRoom`** — both directions of the math already exist (`Main.elm`'s `toRoomPoint`, and a `toScreen` helper — currently a `let`-local closure inside the debug-overlay rendering code, would need promoting to a real function first). Cheap wrapper work once `toScreen` is pulled out to somewhere callable.
- **`findRoom`** — `Engine.Scene.find` already exists and is already used internally (the same `ChangeRoom` handler). Cheap wrapper.
- **`roomSize`** — `Scene.size` is already a decoded field. Cheap wrapper.
- **`findObjectAt` / `findActorAt` / `findActorObjectAt`** — `Engine.Actor.findAt` already does this (actors and objects are unified into one `Actor` type in this engine, so the real API's three-way object/actor split doesn't map 1:1 — worth a small design decision on how much of that distinction to preserve, not a blocker). Cheap wrapper.
- **`clampInWalkbox`** — `Engine.Walkbox.clampToWalkable` already exists (and is exercised by pathfinding today). Cheap wrapper.
- **`currentRoom`** — no live accessor exists yet, but `Zipper.current model.rooms` is already the real, always-current room in `Main.elm`; this is the same shape as `Actor.refreshLiveState` already solves for actors (stamp a live snapshot onto Zak-readable state each tick). Worth building alongside `enterRoom` given its own usage count (41) dwarfs everything but `defineRoom`.

### Real use, mechanism half-built (needs a live state field + wiring, not just a wrapper)

- **`walkboxHidden`** — the actual filtering logic (`Engine.Walkbox.visible : Set String -> List Walkbox -> List Walkbox`) already exists and is unit-tested, but is completely unwired today: no `hiddenWalkboxes`-style state field exists anywhere on the room/model, nothing calls `Walkbox.visible` from `Main.elm` at all (confirmed: zero call sites), so it currently affects neither rendering nor pathfinding. Needs: a mutable per-room hidden-name set, threading it into both the walkbox-outline debug rendering and `Pathfinding.findPath`'s own walkbox list, plus a native to mutate it.
- ~~**`roomLayer`**~~ **Update: shipped** as `Scene.set_layer_visible(scene, layer, visible)`: a scene's `hiddenLayers` set, filtered when its layer meshes are drawn (`Engine.Scene.shownLayerMeshes`). Only the Bathroom calls it, swapping its foreground art with its lighting. The original note follows. — same shape as `walkboxHidden`, for background art layers instead of walkboxes: `Engine.Scene.allSceneLayers`/`entitiesWithZOrder` render every layer unconditionally today, no hidden-layer state exists at all. Needs the same three pieces (state field, filtering, native).

### Blocked on a genuinely missing engine subsystem (real follow-up work, not a wrapper)

- ~~**`roomLightEnable` / `roomLightPosition`**~~ **Update: no longer blocked.** The lighting system exists (`Engine.Lighting`), `ambientLight` shipped as `Scene.set_ambient_light` and `roomLightEnable` as `Scene.enable_light` (`design/Lighting.md`). `roomLightPosition` is never called in DeloresDev's scripts, so it isn't built. The original note follows. (12 + 0 uses; `ambientLight` has since shipped as `Scene.set_ambient_light`, on top of `Engine.Lighting`) — the single biggest coherent block of currently-unbuildable functionality on this whole page) — `Engine.Scene`'s own module doc says outright: *"Deliberately omitted for now: `lights`... a real, substantial piece better tackled as its own follow-up."* Even `ambientLight` itself, though it *is* decoded (a real `Color` field on `Scene`), is dead data today: nothing in `Main.elm`/`Engine.Shaders` ever reads it, so it doesn't tint anything, and there's no native to change it at runtime either. Building any of these three means designing the actual lighting/tinting system first (per-room point lights, ambient tint applied in the shader) — genuinely deferred, not a quick native wrapper.
- **`addTrigger` / `removeTrigger` / `enableTrigger`** (1 + 0 + 9 = 10 combined) — `Trigger` exists only as an `ObjectKind` *classification*, decoded straight off `.wimpy`'s own `trigger: 1` field (an object can be geometrically tagged "this is a trigger zone") — but there is no registration, no actor-position-vs-trigger-hotspot enter/leave detection, and no callback dispatch anywhere in `Main.elm`/`Engine.Actor`. The whole mechanism is unbuilt. And per the finding above, building this *properly* (matching the real engine) means building the automatic wiring — watch for actor-crosses-trigger-hotspot and fire a `trigger`/`triggerEnter`/`triggerLeave` table field automatically — not just three script-facing native functions room scripts would rarely call directly anyway.

## Suggested build order (revised)

1. **`current_room` (the live accessor) + `enter_room` (the native wrapper)** — `enter_room`'s entire hard part already exists (`ChangeRoom`); this is the cheapest, highest-value pair left, and closes a real, already-flagged gap (`MainStreetDoor`'s own door-switch, `AStreet.zak`/`MainStreet.zak`'s doors) that multiple room `.zak` files already call out as blocked on it.
2. **The other "cheap wrapper" group** — `find_room`, `room_size`, `room_to_screen`/`screen_to_room`, `find_object_at`/`find_actor_at`/`find_actor_object_at`, `clamp_in_walkbox` — each just needs a native binding onto an already-working Elm function; batch these together rather than one at a time.
3. **`walkbox_hidden`, `room_layer`** — genuinely useful (11 and 5 real uses), each needs a small but real chunk of new plumbing (a live hidden-set field + wiring), not just a wrapper. Worth doing together since they're structurally identical.
4. **Lighting (`ambient_light`, `room_light_enable`, `room_light_position`; the first two now shipped, see above) and triggers (`add_trigger`/`remove_trigger`/`enable_trigger`)** — both are real, substantial, deliberately-deferred subsystems, not incremental additions. Don't schedule either until there's an actual room/scene that needs it — same "build on demand" call this page already made for `add_trigger` specifically, now extended to the whole lighting group too, now that its scope is confirmed rather than assumed.

Naming is illustrative only (snake_case, per Zak's own convention) — final names/signatures/namespace are still to be decided at implementation time, same caveat as `Actor Functions.md`.
