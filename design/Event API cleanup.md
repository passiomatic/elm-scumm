# Event API cleanup: what the engine calls in the game

The engine calls into the game's Zak code in several places: the `_on_*` globals, `_create_hover_name`, `_verbs_for`, the `Inventory` table, `main()` and the scenes' own `enter`/`exit`. They grew one at a time, each named and called its own way. This page groups them by how the engine uses them, so each group can get one consistent shape. Two steps are done: entering and leaving a scene the same way, and naming the drag and drop of an item as one thing.

Natives were cleaned up before this (2026-10-22): defining a character or a scene is `Actor.define` and `Scene.define`, not underscored system functions.

## The groups

Each call site was read in `Main`, `Engine.Scene` and `Engine.Actor`.

### 1. Player input: start what the player asked for

The engine first stops the selected actor's current action (`cancelAction`), then runs the function as a thread of that actor's action. A new click replaces it. Nothing is returned.

| Function | Called when | Arguments | What Delores does |
|---|---|---|---|
| `_on_object_clicked` | left click on a scene object or inventory item | object | picks the default verb, walks there, runs it |
| `_on_verb_chosen` | a verb picked in the pop-up | object, verb | the same, with the chosen verb |
| `Inventory.on_drop` | an item dropped where `Inventory.on_drag` gave text | item, target | finds the two-object sentence again and runs it |

### 2. UI questions: fill in the engine's widgets

Plain calls, not threads. The engine keeps the answer and throws away every other change the call made, keeping only log lines. So they must not change anything. Some run very often.

| Function | Asked | Arguments | Returns, as the engine reads it |
|---|---|---|---|
| `_create_hover_name` | on every mouse move over something | object | text, or `nil` |
| `_verbs_for` | when the pop-up opens | object | a list of `{ verb, label }` |
| `Inventory.on_drag` | on every move while dragging | item, target | text, or `nil` |
| `Inventory.view` | every frame | actor | a list of `{ item, icon }`. A missing `Inventory` table is allowed (no inventory row); the others log an error if missing |

### 3. World events: something happened during play

Threads that return nothing. The engine fires them and doesn't care what the game does.

| Function | Fired when | Owner | Arguments | What Delores does |
|---|---|---|---|---|
| `_on_actor_arrived` | any actor finishes a walk | that actor's action | actor | runs the verb waiting for the walk (`_exec`), if any |
| `_on_trigger` | an actor enters or leaves a trigger area | current scene | trigger, actor, entered | calls the trigger's `trigger_enter`/`trigger_leave`, handles `once` |
| `_on_animation_trigger` | an animation frame carries a trigger | current scene | actor, name | footsteps through `footstep_sound`, otherwise the actor's `trigger_sound` |

### 4. Lifecycle: things start and end

Threads. The scene rows changed in step 1, below.

| Called | When | Kind | Owner | Required? | Delores uses it for |
|---|---|---|---|---|---|
| `main()` | boot | global | game | yes | defining actors, entering the first scene |
| `scene.enter(self, door)` | scene entered, first | method on the scene | scene | no | per-scene setup |
| `_on_enter_scene(scene)` | scene entered, after `enter` | game notification | scene | no | music pool, ambience |
| `scene.exit(self)` | scene left, first | method on the scene | scene, stopped right after | no | per-scene cleanup |
| `_on_exit_scene(scene)` | scene left, after `exit` | game notification | scene, stopped right after | no | not defined |
| `_on_enter_actor(actor)` | a character enters the current scene, or is placed into it | global | scene | yes, logs an error if missing | `start_blinking` |

## What the grouping shows

- **Groups 3 and 4 are about one thing**: a scene, an actor or a trigger. Delores already passes most of them straight on to a method of that thing: `trigger_enter`, `trigger_sound`, `scene.enter`. They fit TWP's style: the engine calls a method on the thing (`room.enter`, `actorEnter`, `obj.clickedAt`), and game-wide work (the music pool, blinking) goes in a game notification or the game's shared helpers.
- **Groups 1 and 2 are the verb interface**: the default verb, the pop-up, drag sentences, the hover text, the inventory row. That's game-wide policy, not tied to any one thing. It's also the part Maniac Mansion would do differently (a verb grid and a sentence line). So it belongs in one place the game registers, and a game with different widgets would need a different set.
- **Group 2 has a rule the code enforces but nothing documents**: these functions must not change anything, and their return shapes (`{ verb, label }`, `{ item, icon }`) are fixed by the engine's widgets.
- **Group 1's behavior is engine policy**: "stop the current action, run as the selected actor's action". It should be documented, not left for the game to discover.

That suggests two separate designs instead of one handler table:

1. **Groups 3 and 4:** methods on the scene, actor or trigger, plus optional game notifications.
2. **Groups 1 and 2:** a registered verb-interface table.

`main()` stays as it is: making it a language concept is deferred.

## Step 1: enter and exit a scene the same way (done, 2026-10-22)

**The problem.** `Scene.runEnter` called the global `_on_enter_scene`, which then ran the scene's `enter` itself. `Scene.runExit` called the scene's `exit` directly, with no global. This wasn't a design choice. Both used to call the scene's methods directly, until the audio commit (2ab8580, 2026-10-14) needed game-wide work on every entry (music pool, ambience). It routed entry through a new global, DeloresDev's `_enterRoom`. Exit's game-wide work, stopping local sounds, went into Elm (`changeScene`), so exit never got a global.

**The references.**
- DeloresDev is symmetric with globals: `_enterRoom` and `_exitRoom` (`Scripts/Helpers/SystemHelpers.dinky:346`, `:393`) each call `room.enter()` / `room.exit()`.
- TWP calls both a method and a global on each side (`engines/twp/twp.cpp`):
  - on enter, `room.enter(door)`, then the global `enteredRoom(room)` (1651–1665);
  - on exit, `room.exit(nextRoom)`, then the global `exitedRoom(room)` (1699–1723).

**What changed, following TWP.**
- On both sides, `Scene.runEnter` and `Scene.runExit` run the scene's own `enter(self, door)` or `exit(self)`, then the game's `_on_enter_scene(scene)` or `_on_exit_scene(scene)`. Both run as threads the scene owns.
- The two game notifications are optional: a game that doesn't define one gets no error.
- Delores's `_on_enter_scene` now only starts the music pool and ambience. Delores defines no `_on_exit_scene`.
- If a scene's `enter` raises an error, it's logged and the game's `_on_enter_scene` still runs. Before, the error stopped both.
- The music now starts just after the scene's `enter` rather than before it, as in TWP. Both happen in the same tick, since `enter` returns at its first wait.

**Checked.**
- Tests cover the order (the scene's own hook first, then the game's), an error in `enter`, threads started by `_on_exit_scene`, and a game that defines neither.
- Live in Chromium: the door from the Diner to MainStreet works, and the console shows only the known Chuckie warning.

## Step 2: drag and drop as one thing (done, 2026-10-22)

**The problem.** `_drag_sentence(item, target)` and `_on_item_dropped(item, target)` are the two phases of one action, dragging an item and letting go, but their names didn't say so: two different nouns ("sentence", "item"), and nothing marked the first as happening during the drag. `_drag_sentence` also returned a whole sentence, `{ verb, noun1, noun2, label }`, of which the engine read only `label`.

**What changed.**
- Both moved into the `Inventory` table, next to `view`: every drag starts from an inventory slot, so the inventory row's whole contract is now one table.
- They're named as events of the drag: `Inventory.on_drag(item, target)` while dragging, `Inventory.on_drop(item, target)` on release.
- `on_drag` returns the text to show, or `nil`, like `_create_hover_name`. It's the one `on_` handler whose answer the engine reads, and it's a query: what it changes is thrown away.
- The engine calls `on_drop` only when `on_drag` gave text, as the selected actor's new action, as before (`Engine.startFieldThread`, the thread counterpart of `queryField`).
- A game with no `Inventory` table has nothing to drag, so no error. An `Inventory` without `on_drag` or `on_drop` is logged as an error when the engine needs one.
- Delores keeps the sentence building as its own helper, `_drop_sentence` (`SystemHelpers.zak`); both handlers use it (`InventoryHelpers.zak`).
- The guide moved the two entries from `guide/Input.md` to `guide/Inventory.md`.

## Open

- **`_on_enter_actor` is the only lifecycle global still required.** TWP calls `room.actorEnter(actor)` if the scene has one, then the optional global `actorEnter`. It can follow step 1's pattern.
- **`exit` and `_on_exit_scene` end silently at their first wait** (`design/TWP-like Model.md`, "Open questions"). Step 1 doesn't change this.
- **Names and registration.** The notifications keep the `_on_*` style for now. Their final names, and how a game registers the verb interface (groups 1 and 2), come in the next steps.
- **A guide page, "what a new game must provide"**, once the shapes settle. Then `SystemHelpers.zak` gets split, and Maniac Mansion is ported to the finished API.
