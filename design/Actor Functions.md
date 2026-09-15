# Actor functions: DeloresDev's real API, ranked by actual use

None of this is implemented in Zak yet — `Thread` (see `design/Zak Built-in Functions.md`) is the only namespace that exists so far. This page exists to answer a different question first: *when* game-specific natives (a hypothetical `walk_to`/`say_line`, sketched but left undesigned in `design/Overview.md`'s "On scripting" section) actually get built, which ones are worth building first? Guessing from the API surface alone would repeat the exact mistake this project has already caught itself making once (`yield_here`/`breakhere`, kept in an early design pass on the assumption a frame-counted wait would matter, until checking the real `.dinky` corpus showed zero uses of it anywhere) — so this page checks usage before ranking, the same way, rather than after.

## Source and method

The catalog itself is DeloresDev's own `actor_functions.html` (a Terrible Toybox internal reference page, name-identical to their real Squirrel-based actor API — most descriptions there are still `TBD` in the source document itself, not just here). Usage counts are `grep -c` over all 49 `.dinky` files in the real DeloresDev game source (`/Users/andrea.peltrin/Projects/DeloresDev`), matching each function name immediately followed by `(` — spot-checked (`sayLine`, `actorAt`, `playAnimation`) against the actual call sites to confirm these are genuine direct calls, not something wrapped in a `#macro` that would inflate or hide the real count (the way `Defines.dinky`'s `quickDelay`/`breakwhile` macros wrap `breaktime` — no equivalent wrapping exists for any function below).

## Table

| Function | Description | Dinky uses |
|---|---|---|
| `sayLine()` / `sayLine(text)` / `sayLine(actor,text)` | Actor talks using `text`; no-arg form stops everyone talking, `null` text skips the line. | **336** |
| `playAnimation(actor,animation[,loop])` | Plays a named animation, looping if set. | **66** |
| `actorAt(actor,[room,]pos\|object\|actor)` | Places an actor at a position/object/another actor's spot. | **43** |
| `actorWalkTo(actor,pos\|object\|actor[,dir])` | Walks actor to a target, then faces `dir`. | **33** |
| `isActorInRoom(actor[,room])` | True if actor is in `room` (or the current room if omitted). | 22 |
| `actorTurnTo(actor,pos\|dir\|object\|actor)` | Turns to face a target over 2 frames. | 22 |
| `actorHideLayer(actor,layer[,state=true])` | TBD in the source doc — per-layer sprite visibility. | 20 |
| `actorUsePos(actor,pos[,facing])` / `actorUsePos(actor[,facing])` | Sets/returns the actor's "use" position (typically set from a spot with a facing direction). | 16 |
| `actorPosition(actor)` | Returns the actor's position. | 13 |
| `actorFace(actor,pos\|dir\|object\|actor)` | Instantly turns to face a target. | 11 |
| `actorShowLayer(actor,layer[,state=true])` | TBD in the source doc — counterpart to `actorHideLayer`. | 8 |
| `isActorWalking(actor)` | True if the actor is currently walking. | 6 |
| `isActorTalking(actor)` | True if the actor is currently talking. | 6 |
| `actorLockFacing(actor,ok_dirs)` | Restricts facing to a set of allowed directions. | 6 |
| `isActorInTrigger(actor,trigger)` | True if the actor is inside a trigger volume. | 5 |
| `actorWalkForward(actor,dist)` | Walks forward `dist` px — mainly used when entering rooms. | 5 |
| `actorUseWalkboxSet(actor,set)` | Assigns which walkbox set an actor uses; `0` disables walkboxes. | 4 |
| `actorStopWalking(actor)` | Stops a walking actor. | 3 |
| `actorScaleTo(object,scale,time[,curve])` | Animates scale to a target value over time. | 3 |
| `actorRemapAnimation(actor,remap_table\|null)` | Remaps animation names (e.g. `walk` → `climb`); one level only, no chaining. | 3 |
| `actorFastWalk(actor,state)` | Gets/sets fast-walk mode. | 3 |
| `actorAlphaTo(object,alpha,time[,curve])` | Animates alpha (transparency) over time. | 3 |
| `actorOffsetTo(object,point,time[,curve])` | Animates a render offset over time. | 2 |
| `actorOffset(actor,point)` | Sets a render offset instantly; doesn't affect render/sort order. | 2 |
| `objectAt(object,pos)` | Places an object at a position. | 1 |
| `isActor(actor\|object)` | True if the value is an actor, as opposed to a plain object. | 1 |
| `createActor(key,actor_table[,anim_file])` | Defines a new actor. | 1 |
| `actorUsePos2(actor,pos)` / `actorUsePos2(actor)` | A secondary use-position variant. | 1 |
| `actorScale(actor,scale)` | Sets scale instantly. | 1 |
| `actorPos(actor)` | The actor's own room position — not the use position (see `actorUsePos`). | 1 |
| `actorFacing(actor)` | Returns the actor's current facing direction. | 1 |
| `actorDistanceTo(actor)` | Distance to another actor. | 1 |
| `actorAlpha(actor,alpha)` | Sets alpha instantly. | 1 |
| `cameraOffset(actor,point)` | Camera-follow offset from the actor. | 0 |
| `actorUseLighting(actor\|object,state)` | Toggles room-lighting effect on an actor/object. | 0 |
| `actorColor(actor[,color])` | Sets/gets the actor's tint color. | 0 |

## Reading the ranking

`sayLine` and `playAnimation` alone account for roughly two-thirds of every call in the table combined (~400 of ~600) — dialogue and animation triggering dominate everything else by a wide margin. `actorAt`/`actorWalkTo` are the other clear must-haves: placement and movement, matching the `walk_to`/`say_line` pair `design/Overview.md` already sketched as illustrative examples before any of this usage data existed to back the choice. That's four functions, evidence-backed as the actual core of the game's own scripting traffic.

A real second tier follows — `isActorInRoom`, `actorTurnTo`, `actorHideLayer`, `actorUsePos`, `actorPosition`, `actorFace` — each used often enough to matter (8–22 uses) but clearly secondary to the top four.

Everything at 1 or 0 uses is genuine long tail, with one caveat worth remembering before deprioritizing on count alone: `createActor` sits at 1 use despite being the actor-definition primitive (`design/Overview.md`'s `define_actor`) — a low count there reflects that it's a one-time, per-actor setup call, not a runtime one, so low *frequency* doesn't mean low *importance* the way it does for the rest of this list. The 0-use rows (`cameraOffset`, `actorUseLighting`, `actorColor`) are the closest thing to real candidates for "maybe never" — genuinely unused anywhere in the actual shipped game, the same category `yield_here`/`breakhere` turned out to be in before it was cut.

## Suggested build order

1. **Done, shipped, live-verified.** `say_line`, `play_animation` (unified with `loop_animation` once Zak got real default-argument support — see `design/Engine Implementation.md`'s "Costume" section), `walk_to`, `actor_at` — covered the overwhelming majority of real script traffic.
2. **Narrowed and split once actually scoped against real usage, not just the doc's own descriptions — see `design/Engine Implementation.md`'s "Actor verb-execution natives" section for the full reasoning**:
   - `face` — **done, shipped.** Folds `turn_to`/`face` into one instant facing change (direction-only; the real `pos|object|actor` target forms hit the same open "polymorphic target" question `walk_to`'s own `target` already has).
   - `use_position` — **done, shipped.** Both position and direction always required (every real `actorUsePos` call site checked is the 2-arg setter form, definition-time-adjacent like `actor_at`).
   - `is_actor_in_room`, `position`, `is_actor_walking`, `is_actor_talking` — **blocked, not a simple "build it" item**: all four are query functions needing a native to read live actor/room state, which `Zak.Runtime.State` has no capability for at all today (confirmed: no existing native, and no existing precedent anywhere in this codebase, reads anything beyond the Zak-only heap/threads/effects). A real, separate architecture question — not attempted alongside `face`/`use_position`.
   - `hide_layer`/`show_layer` — **done, shipped.** `Engine.Actor.rigEntities` no longer hardcodes `body`/`head1`/`blink` — it draws every layer a costume's resolved animation defines, minus whatever a new `Actor.hiddenLayers : Set String` field names (`visibleLayers`). Confirmed real semantics directly from source before building: `actorHideLayer`/`actorShowLayer(actor,layer[,state=true])` are the *same* underlying "set this layer's visibility" primitive under two names, not independent operations — `IdleHelpers.dinky`'s `actorEyesLook` toggles `eyes_left`/`eyes_right` by flipping the identical boolean (`YES`/`NO`) on the identical `actorShowLayer(actor, layer, state)` call shape. Shipped as one shared Elm implementation parameterized by what `state=true` means for each name, matching that finding directly. `blink` keeps its own separate, pre-existing timing gate on top of the hidden-layers check (a real, scripted idle behavior — DeloresDev's own `watchBlink` — that visibility alone shouldn't control).
   - `stop_walking` — **done, shipped.** Mirrors `silence`'s existing "remove one specific motor kind" shape exactly, against `Walking` instead of `Talking` — no new architecture needed at all.
   - `walk_forward` — **done, shipped.** The native itself carries only the actor id and a distance (it only ever sees the actor's static, author-time Zak table, same query-state gap as above) — the actual target math (current anchor position + direction → a new anchor target) is resolved live in `Main.elm`'s `applyChangesHelp`, the one place `model.actors` is actually in scope, which then delegates into the already-existing `ActorWalkTo` case rather than duplicating any walk-start logic. See `design/Engine Implementation.md`'s "Actor verb-execution natives" section for the full mechanism.
   - `set_hotspot` — **done, shipped, new (not in the original ranking table above — surfaced while porting `_defineActor`).** Closed a real, live bug: only JSON-driven objects ever got a real clickable region; a `define_actor`'d actor (Delores, Coroner) was stuck at `Geometry.rectZero` — unclickable — forever. `define_actor` itself now auto-applies a default hotspot to every actor it defines, matching real `_defineActor`'s own unconditional `actorHotspot(...)` call.
3. **Porting DeloresDev's real `_defineActor` (`ActorHelpers.dinky`) into `define_actor` itself — done, shipped.** Checked every piece of the real function against this engine's capabilities: the `is_string`/`is_table`/duplicate-name guards, the raw `roottable()` registration, and `createActor(...)`'s own default-costume handling all turned out to already be covered by existing language guarantees or mechanisms, needing nothing new. `registerVerbs`'s one real behavioral payload (a `default_verb` fallback) is already implemented, more dynamically even, by `Engine.Actor.defaultVerb`. `setdelegate(actor, base_actor)` has no Zak equivalent (no metatable mechanism) — replaced with an eager `Table.clone`+`Table.each` merge of a new `_base_actor` template instead of Squirrel's lazy delegate fallback; that template carries `base_actor`'s genuinely portable fields (`talkColor`, `enter`, `exit` no-ops, and now `hide_default_layers` — see below) — `_tostring` stays out, since Zak has no operator-overload/metamethod mechanism to attach it to at all. `min_use_dist`/`min_talk_dist`/`cantReach` (distance-gated verb reachability) is a new, evidenced open point of its own — see `design/Engine Implementation.md`.
4. **`_base_actor.hide_default_layers(self)` — done, shipped**, once `hide_layer`/`show_layer` existed to build it on. Real `_defineActor` calls `actor.hideLayers()` unconditionally (`hideLayers()` itself a one-line delegate to `hideDefaultLayers()`, confirmed the only call site anywhere in the real corpus) — this port goes straight to `hide_default_layers`, called the same way, unconditionally, from `define_actor`'s own Zak body. Ports the real hidden-layer list (`foil_hat`/`pirate_hat`/`splash`/`eyes_left`/`eyes_right`/`head2`-`head6` hidden, `head1` shown) with **one deliberate deviation**: the real list also hides `blink`, relying on a separate `watchBlink` script (a per-actor timed thread) to show it back — not built here, a separate, bigger feature. Our own `blink` already draws automatically via its own independent timing gate (`Engine.Actor.visibleLayers`), so hiding it by default here would silently regress default blinking with nothing to ever un-hide it — left out of the port on purpose.
5. **Automatic room-driven actor scaling — done, shipped.** `actorScale(actor,scale)`/`actorScaleTo(object,scale,time[,curve])` looked like the obvious next build, but checking real usage first (the same rigor this whole ranking is built on) found they're the *opposite* of systemic: **4 total real calls, all in one file** (`Ending.dinky`, a surreal void-room cutscene with no room-scaling data of its own), never touched anywhere else in ~20 playable rooms. Cross-checked against `engines/twp` (ScummVM's real Thimbleweed Park reimplementation, `scenegraph.cpp`'s `ActorNode::getScale()`) and confirmed independently: real scale is **primarily automatic**, a per-room piecewise-linear Y-position→scale curve (`room->getScaling(actor.y)`) — every real DeloresDev room (12 of 49) authors this via a `scaling: ["<scale>@<y>", ...]` block, and this engine already had the data (`src/Game/Diner.json`'s own real `"scaling": ["1.304@14", ".80@82"]`) and the parsing code (`Engine.Scene.parseScaling`/`Engine.Scale`) sitting unused. Wired in: `Engine.Scene.scaleAt` (the clamped linear interpolation itself), threaded through `Engine.Shaders.frameEntity`/`Engine.Actor.rigEntities`/`toEntity`, resolved per-actor in `Main.elm`'s `actorEntities` from the actor's own anchor Y. Applies only to real, moving actors (`rigEntities`) — never to static room objects (`flatEntity`), matching `engines/twp`'s own `ActorNode`-only override exactly. `Actor.scale`/`Actor.scale_to` (the rare script override) stay explicitly deferred — given the real 4-call usage, they're a "build on demand" item like everything below, not a priority.
6. Everything else — build on demand, when an actual Zak script needs it, not speculatively.

Naming here is illustrative (snake_case, following Zak's own convention — see `design/Zak Built-in Functions.md`'s "Naming: `yield`, not `break`" for why Zak departs from the reference engine's camelCase rather than porting names unexamined); shipped names may differ slightly from a function's own real reference name where evidence justified it (`turn_to`/`face` → just `face`; `use_pos` → `use_position`, spelled out).
