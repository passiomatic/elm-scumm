# Room functions: DeloresDev's real API, ranked by actual use

Same exercise as `design/Actor Functions.md`, one page over: catalog DeloresDev's real room API, then rank it by actual use in the shipped game before guessing what Zak needs first. Nothing here is implemented in Zak yet.

## Source and method

The catalog is DeloresDev's own `room_functions.html`. Usage counts are over all 49 `.dinky` files in the real DeloresDev game source, matching each function name immediately followed by `(`.

One refinement over the actor-functions pass: this time the count strips `/* ... */` block comments and `//` line comments from every file first, rather than counting raw text matches. That caught a real false positive — a naive count put `addTrigger` at 2 uses, but one of those was inside `SystemHelpers.dinky`'s own `/*{{ ... }}*/` doc-comment block (*"finally, it will try and call the code passed during a `addTrigger()` call"* — prose describing the function, not a call to it). The actor-functions pass didn't hit this problem (spot-checking happened to land on genuine calls each time), but doing it properly this time is the more reliable method going forward, not a one-off fix.

## The `addTrigger`/`enableTrigger` finding

Worth stating plainly, since it changes how the low counts below should be read: room scripts almost never call `addTrigger` directly. Checking where the one real call in the whole corpus actually lives (`SystemHelpers.dinky`'s own `_enterObject` helper) shows the engine wires triggers up *automatically* — any object with a `trigger`/`triggerEnter`/`triggerLeave` **field** defined on its own table gets `addTrigger`+`enableTrigger` called for it on room entry, with no explicit call needed from the room's own script at all. `enableTrigger`'s 9 explicit calls are the *exception* case — dynamically toggling an already-registered trigger on/off mid-scene (`BookStore.dinky`'s ladder, for one) — not the normal way a trigger gets created. This is the same shape as `createActor`'s low count in the actor-functions page: a primitive that's rarely *called* because the common case is declared data (a table field) that something else consumes automatically, not a frequency signal about how important the underlying mechanism is.

## Table

| Function | Description | Dinky uses |
|---|---|---|
| `defineRoom(table)` | Defines a room using `table` as its code; adds `_id`/`_key` to it. | **23** |
| `roomLightEnable(id, state)` | Enables or disables a room light. | 12 |
| `walkboxHidden(name, state)` | Sets a walkbox's hidden state; returns the count of walkboxes affected. | 11 |
| `enableTrigger(trigger_id, state)` | Enables/disables a trigger — the runtime on/off toggle, not initial registration (see finding above). | 9 |
| `enterRoom(room\|object[,door])` | Enters a new room; an `object` argument uses its own room, a `door` argument positions the camera there. | 8 |
| `ambientLight([room,]color)` | Sets the ambient light for a room. | 6 |
| `roomLayer(room, layer, state)` | Shows or hides a room layer. | 5 |
| `roomToScreen(point)` | Room coordinates → screen coordinates. | 4 |
| `findRoom(name\|id\|room)` | Returns a room from its name, id, or table. | 3 |
| `roomSize(room)` | Returns a room's size, based on its image size. | 3 |
| `screenToRoom(point)` | Screen coordinates → room coordinates. | 3 |
| `addTrigger(trigger, func)` | Registers a trigger, returning its id — almost always called by the engine's own `_enterObject`, not by room scripts directly (see finding above). | 1 |
| `findObjectAt(pos)` | Returns a touchable object at room coordinates. | 1 |
| `findActorObjectAt(pos)` | Returns a touchable actor *or* object at room coordinates (actors take priority; never returns `selectedActor`). | 1 |
| `clampInWalkbox(pos[,pos2])` | Finds a point clamped inside the room's walkboxes. | 1 |
| `removeTrigger(object\|id)` | Removes a trigger from the room. | 0 |
| `findActorAt(pos)` | Returns a touchable actor at room coordinates. | 0 |
| `roomLightPosition(id, pos\|object)` | Sets a room light's position. | 0 |

## `currentRoom`: not a function, but worth building for early anyway

The source doc's own intro calls out a global `currentRoom` variable that always holds the current room — not part of the function list above, so it's easy to miss counting it at all. It shouldn't be: `currentRoom` itself is referenced **41 times** across the corpus, more than every function in this table except `defineRoom`. Most of that usage is scripts reading room-specific state off it directly (`currentRoom == Bathroom`, `currentRoom?[subject._key + "PhotoSpot"]`), not calling anything. Whatever Zak's eventual room-integration story is, a live `current_room`-style accessor is at least as load-bearing as `enterRoom` itself — worth planning for from the start, not tacked on once someone notices a script needs it.

## Suggested build order

1. `enterRoom`, `current_room` (the accessor, not a function in the source doc but the heaviest-used single name on this page) — the actual room-transition primitive plus the state every other room-aware script reads. `Main.elm`'s existing `WorldChange` already has a `ChangeRoom` case (see the engine-integration gap analysis) that this would plug straight into.
2. `defineRoom` — needed the moment room content is authored as Zak tables rather than hand-written Elm, matching this page's own `createActor`-style caveat: low per-script call count, but a one-time-per-room primitive nothing else can substitute for.
3. `room_light_enable`, `walkbox_hidden`, `enable_trigger`, `ambient_light`, `room_layer` — the real second tier, each with enough genuine uses (5–12) to matter once the core loop above works.
4. Everything else — build on demand. In particular, don't build `add_trigger` as a script-facing primitive at all until something actually needs to register a trigger *outside* the declare-a-`trigger`-field-and-let-the-engine-handle-it path the real engine already uses for every normal case.

Naming is illustrative only (snake_case, per Zak's own convention) — final names/signatures/namespace are still to be decided at implementation time, same caveat as `Actor Functions.md`.
