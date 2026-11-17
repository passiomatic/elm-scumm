# Event API cleanup: what the engine calls in the game

The engine calls into the game's Zak code in several places: the `_on_*` globals, `_create_hover_name`, `_verbs_for`, the `Game` and `Inventory` tables, `main()` (now `boot()` and `new_game()`) and the scenes' own `enter`/`exit`. They grew one at a time, each named and called its own way. This page groups them by how the engine uses them, so each group can get one consistent shape. Six steps are done: entering and leaving a scene the same way, naming the drag and drop of an item as one thing, moving the world events into a `Game` table, calling a trigger's own hooks, moving the click, hover text and verb menu into an `Input` table, and one way for the engine to call any of them, `Engine.Callback`.

Natives were cleaned up before this (2026-10-22): defining a character or a scene is `Actor.define` and `Scene.define`, not underscored system functions.

## The groups

Each call site was read in `Main`, `Engine.Scene` and `Engine.Actor`.

### 1. Player input: start what the player asked for

The engine first stops the selected actor's current action (`cancelAction`), then runs the function as a thread of that actor's action. A new click replaces it. Nothing is returned.

| Function | Called when | Arguments | What Delores does |
|---|---|---|---|
| `Input.on_click` | left click on a scene object, an actor or an inventory item | object | picks the default verb, walks there, runs it |
| `Input.on_verb_chosen` | a verb picked in the pop-up | object, verb | the same, with the chosen verb |
| `Inventory.on_drop` | an item dropped where `Inventory.on_drag` gave text | item, target | finds the two-object action again and runs it |

### 2. UI questions: fill in the engine's widgets

Plain calls, not threads. The engine keeps the answer and throws away every other change the call made, keeping only log lines. So they must not change anything. Some run very often.

| Function | Asked | Arguments | Returns, as the engine reads it |
|---|---|---|---|
| `Input.on_hover` | on every mouse move over something | object | text, or `nil` |
| `Input.verb_menu` | when the pop-up opens | object | a list of `{ verb, label }` |
| `Inventory.on_drag` | on every move while dragging | item, target | text, or `nil` |
| `Inventory.items` | every frame | actor | a list of `{ item, icon }`. Missing means no inventory row, and isn't an error |

### 3. World events: something happened during play

Threads that return nothing. The engine fires them and doesn't care what the game does. The `Game` ones are optional (step 3).

| Function | Fired when | Owner | Arguments | What Delores does |
|---|---|---|---|---|
| `Game.on_actor_arrived` | any actor finishes a walk | that actor's action | actor | runs the verb waiting for the walk (`_next_action`), if any |
| `trigger.trigger_enter` / `trigger_leave` | the selected actor enters or leaves a trigger area | current scene | self, actor | per trigger: a sliding door opens, a line is said (step 4) |
| `Game.on_animation_triggered` | an animation frame carries a trigger | current scene | actor, name | footsteps through `footstep_sound`, otherwise the actor's `trigger_sound` |
| `Game.on_yack_started` | a conversation starts, before its first line | the conversation, which waits for it | actor, other | the two face each other |
| `Game.on_yack_ended` | a conversation ends | current scene | actor, other | each actor's own `end_yack` |

### 4. Lifecycle: things start and end

Threads. The scene rows changed in step 1, and the `Game` names in step 3, below.

| Called | When | Kind | Owner | Required? | Delores uses it for |
|---|---|---|---|---|---|
| `boot()` | every start, a load included | global | game | yes | defining actors and scenes |
| `new_game()` | a new game, not a load | global | game | yes | selecting Delores, dealing the stories, entering the first scene |
| `scene.enter(self, door)` | scene entered, first | the scene's hook | scene | no | per-scene setup |
| `Game.on_entered_scene(scene)` | scene entered, after `enter` | game notification | scene | no | music pool, ambience |
| `scene.exit(self)` | scene left, first | the scene's hook | scene, stopped right after | no | per-scene cleanup |
| `Game.on_exited_scene(scene)` | scene left, after `exit` | game notification | scene, stopped right after | no | not set |
| `Game.on_actor_entered(actor)` | a character enters the current scene, or is placed into it | game notification | scene | no | `start_blinking` |

## What the grouping shows

- **Groups 3 and 4 are about one thing**: a scene, an actor or a trigger. Delores already passes most of them straight on to a hook of that thing: `trigger_enter`, `trigger_sound`, `scene.enter`. They fit TWP's style: the engine calls the thing's own function (`room.enter`, `actorEnter`, `obj.clickedAt`), and game-wide work (the music pool, blinking) goes in a game notification or the game's shared helpers.
- **Groups 1 and 2 are the verb interface**: the default verb, the pop-up, drag sentences, the hover text, the inventory row. That's game-wide policy, not tied to any one thing. It's also the part Maniac Mansion would do differently (a verb grid and a sentence line). So it belongs in one place the game registers, and a game with different widgets would need a different set.
- **Group 2 has a rule the code enforces but nothing documents**: these functions must not change anything, and their return shapes (`{ verb, label }`, `{ item, icon }`) are fixed by the engine's widgets.
- **Group 1's behavior is engine policy**: "stop the current action, run as the selected actor's action". It should be documented, not left for the game to discover.

That suggests two separate designs instead of one handler table:

1. **Groups 3 and 4:** hooks of the scene, actor or trigger, plus optional game notifications.
2. **Groups 1 and 2:** a registered verb-interface table.

`main()` stays as it is: making it a language concept is deferred. (Since renamed `boot()` and split from `new_game()`, for save games: `design/Save Games.md`.)

## Step 1: enter and exit a scene the same way (done, 2026-10-22)

**The problem.** `Scene.runEnter` called the global `_on_enter_scene`, which then ran the scene's `enter` itself. `Scene.runExit` called the scene's `exit` directly, with no global. This wasn't a design choice. Both used to call the scene's hooks directly, until the audio commit (2ab8580, 2026-10-14) needed game-wide work on every entry (music pool, ambience). It routed entry through a new global, DeloresDev's `_enterRoom`. Exit's game-wide work, stopping local sounds, went into Elm (`changeScene`), so exit never got a global.

**The references.**
- DeloresDev is symmetric with globals: `_enterRoom` and `_exitRoom` (`Scripts/Helpers/SystemHelpers.dinky:346`, `:393`) each call `room.enter()` / `room.exit()`.
- TWP calls both the room's own function and a global on each side (`engines/twp/twp.cpp`):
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
- `on_drag` returns the text to show, or `nil`, like `_create_hover_name` (now `Input.on_hover`, step 5). It's the one `on_` handler whose answer the engine reads, and it's a query: what it changes is thrown away.
- The engine calls `on_drop` only when `on_drag` gave text, as the selected actor's new action, as before.
- A game with no `Inventory` table has nothing to drag, so no error. (Step 3 made every missing handler silent.)
- Delores keeps the action building as its own helper, `_drop_action` (`Inventory.zak`, renamed from `_drop_sentence` later); both handlers use it (`Inventory.zak`).
- The guide moved the two entries from `guide/Input.md` to `guide/Inventory.md`.

## Step 3: the world events in a `Game` table (done, 2026-10-23)

**Which events.** A `Game` table fits one kind of call: something happened in the world, and the game reacts game-wide, with no single scene, actor or trigger it belongs to. Five of them:

| Was | Now |
|---|---|
| `_on_enter_scene(scene)` | `Game.on_entered_scene(scene)` |
| `_on_exit_scene(scene)` | `Game.on_exited_scene(scene)` |
| `_on_enter_actor(actor)` | `Game.on_actor_entered(actor)` |
| `_on_actor_arrived(actor)` | `Game.on_actor_arrived(actor)` |
| `_on_animation_trigger(actor, name)` | `Game.on_animation_triggered(actor, name)` |

**Names.** Past tense, since each fires after the fact. When `Game.on_entered_scene` runs, the scene's own `enter` has already started, so the scene's hook does the entering (`scene.enter`) and the notification says it happened, as TWP's `enteredRoom`/`exitedRoom`. "actor entered" puts the subject first, where the scene ones imply it.

**Left out.**
- `_on_trigger`: Delores only passes it on to the trigger's `trigger_enter`/`trigger_leave`, so it belongs on the trigger, as a hook the engine calls (step 4).
- `main()`: deferred as a language concept. Now `boot()` and `new_game()`.
- The click, hover text and verb menu calls (`_on_object_clicked`, `_on_verb_chosen`, `_create_hover_name`, `_verbs_for`): a widget's contract, as `Inventory` is the inventory row's, for a widget table of their own (step 5).

**The engine provides the tables, the game fills them in.**
- `Engine.Natives.System` became `Engine.Natives.Game`. It gives the game two tables: `Game`, holding `Game.time()` (the global `time()` before), and an empty `Inventory`.
- The game sets its handlers as fields (`Game.on_entered_scene = function(scene): ... end`), and Delores's `Inventory.view`/`on_drag`/`on_drop` moved to the same style, so one rule covers both tables.
- Replacing a table (`const Game = { ... }`) compiles and throws away the engine's, `Game.time` with it, with no error (checked against elm-zak). The guide warns about it; making natives constant, a parked Zak change, would turn it into an error.
- Every handler is optional, and silent when missing: `_on_enter_actor` was required before, and an `Inventory` without one of its functions was logged.
- The engine looks a handler up with `Engine.startHandler` (threads) and `Engine.queryField` (queries). `startHandler` replaced step 2's `startFieldThread`, and its name is provisional, until the engine's ways of calling into Zak get one design.
- New guide page: `guide/Game.md`.

## Step 4: a trigger's own hooks (done, 2026-10-23)

**The problem.** The engine called the global `_on_trigger(trigger, actor, entered)`, and Delores's only passed the call on, to the trigger's `trigger_enter(self, actor)` or `trigger_leave(self, actor)`, after turning off a trigger with `once`. The engine already knew those two names: it arms only the triggers that have one (`Engine.Trigger.arm`).

**The references.** TWP's engine calls the trigger's own enter or leave closure, in a thread of its own, with the trigger as `this` and the actor as the argument (`twp.cpp:1969-2018`). DeloresDev's `_triggerCallback` adds `once`, `any_actor` and a combined `trigger(actor, state)` in script; no ported scene uses any of them, and only one unported trigger, MainStreet's `WillieMeetTrigger`, has `once`.

**What changed.**
- The engine calls `trigger_enter(self, actor)` and `trigger_leave(self, actor)` itself, as a thread of the current scene (`Engine.Actor.runCrossing`), as it calls a scene's `enter`/`exit`. A trigger without the hook changes nothing. No new `Engine.*` helper: it uses `Engine.startThread`.
- `_on_trigger` is gone, from Delores and the test fixture.
- `once` is gone: a trigger that fires once calls `Scene.disable_trigger(self)` first, in its `trigger_enter`. `any_actor` and `trigger(actor, state)` stay unported: only the selected actor sets a trigger off.
- The names stay DeloresDev's `trigger_enter`/`trigger_leave` (decided 2026-10-23): a trigger is an object, and objects have an `enter` of their own in DeloresDev, and the hooks of things (`scene.enter`, `scene.exit`) have no `on_` prefix.
- `guide/Scene.md` gained a "Triggers" section.

## Step 5: the click, hover text and verb menu in an `Input` table (done, 2026-11-03)

**The problem.** The last four engine-called globals were named four ways: `_on_object_clicked` and `_on_verb_chosen` as events, `_create_hover_name` after DeloresDev's own function, and `_verbs_for`, which named neither the widget nor what it returns. All four mean the player pointing at or clicking a thing: a scene object, an actor or an inventory item.

**Why not `Game`.** `Game` is for what happens in the world (step 3). These four are the contract of one part of the UI, as `Inventory` is the inventory row's, and the part a game with other widgets (Maniac Mansion's verb grid and sentence line) would replace as a whole. The guide page was already called "Input".

**What changed.**

| Was | Now | Kind |
|---|---|---|
| `_create_hover_name(object)` | `Input.on_hover(object)`, text or `nil` | query, like `Inventory.on_drag` |
| `_on_object_clicked(object)` | `Input.on_click(object)` | event, like `Inventory.on_drop` |
| `_verbs_for(object)` | `Input.verb_menu(object)`, a list of `{ verb, label }` | query, like `Inventory.items` |
| `_on_verb_chosen(object, verb)` | `Input.on_verb_chosen(object, verb)` | event |

- `Engine.Natives.Game` gives the game a third table, an empty `Input`, and Delores's `SystemHelpers.zak` and `VerbHelpers.zak` set the four fields.
- `Main` looks them up with `Engine.queryField` and `callHandler`, as for `Inventory`, so every one is optional and silent when missing: no hover text, a click does nothing, no menu opens. Before, a missing global was logged. `Main.callZak` went with them.
- What the engine does is unchanged: an event stops the selected actor's current action and runs as its new one, and a query's changes are thrown away.
- `guide/Input.md` was rewritten around the table, as `guide/Inventory.md` is.
- `Inventory.view(actor)` became `Inventory.items(actor)`, which names what it returns, the actor's items with their icons. "Item" is the word everywhere else (`Items`, `Inventory.define`, `Engine.Ui.Inventory`'s `Entry`), and "object" would mean a scene object.

## Step 6: one way to call into the game, `Engine.Callback` (done, 2026-11-04)

**The problem.** The engine's calls into Zak grew a variant per step: `Engine.call`, `callGlobal`, `startThread`, `startGlobalThread`, `startHandler`, `handler`, `queryGlobal` and `queryField`, plus `Main`'s `callHandler` and `keepLogs`. Four of them had no caller left outside the tests.

**What changed.**
- Every function the engine calls is a callback, DeloresDev's word (its help docs file `_startYack` and the like under `gamesystem_callbacks`). `Engine.Callback.Callback` says where the engine finds one: `Game`, `Input` or `Inventory` for a handler, by its field (`Callback.Input "on_click"`), or `Hook table field` for a scene's or a trigger's own (`Callback.Hook scene "enter"`).
- `Callback.run owner callback args` is an event: a thread `owner` owns. `Callback.query read callback args` is a query: its answer, read into Elm data by `read` in the world the call left (a table the call made only exists there), and the world back as it was, with only what the call logged. `Callback.find` gives the function itself, for `Yack.start`, which waits on the thread.
- A callback the game didn't set does nothing, an event's error is logged, and so is a query's, which then has no answer.
- `Engine` keeps only the ids; they later moved to `Engine.Actor` and `Engine.Scene`, and `Engine` went (2026-11-04). The test-only global helpers moved into the tests (`Test.Engine.Calls`).
- The vocabulary: a **handler** is a function the game sets in one of the engine's tables, a **hook** one in a scene's or a trigger's own table, and a **callback** either. There are no methods: a function in a Zak table gets `self` as an argument like any other.

## Open

- **`exit` and `Game.on_exited_scene` end silently at their first wait** (`design/Unimplemented.md`, "An `exit` that waits ends silently"). Steps 1 and 3 don't change this.
- **A per-scene `actor_enter`**, as TWP's `room.actorEnter(actor)` before its global `actorEnter`, if a scene needs one.
- **A guide page, "what a new game must provide"**, once the shapes settle. Then ~~`SystemHelpers.zak` gets split~~ (done 2026-10-26: `VerbHelpers.zak`, `DoorHelpers.zak`, `YackHelpers.zak`, and a few helpers into the existing files), and Maniac Mansion is ported to the finished API.
