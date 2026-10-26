# TWP-like Model

How TWP's engine and its Squirrel scripts work together, why ours keep hitting gaps where TWP's don't, and a proposal to bring ours closer to TWP while keeping Zak a separate language that knows nothing about the game. Written 2026-10-20, during the threads, input and cutscene work (`design/Cutscene.md`). Adopted the same day; the work is on the `twp` branch of both repos, merged back only if it succeeds. Zak stays a standalone repo and package (2026-10-21): the roadmap below goes as far as it can without compromising that.

## Why this came up

While porting threads, input and cutscenes, the engine kept running into things Zak couldn't do, and each one became a new piece of Zak's public API: waits the host defines, threads that exist from their first instruction, host natives added to Zak's own namespaces, and next `Zak.isThreadRunning`. Meanwhile the engine side grew workarounds that were rejected in review: Zak source inside Elm strings, a hidden `_cutscene` global, and actor state copied onto Zak tables every frame.

That raised the question of merging Zak back into the engine. The worry against it: the separation is what keeps hacks out, and without it every shortcut across the line looks reasonable, one at a time. TWP keeps its language completely separate and never had these problems, so it's the place to look first.

## How TWP does it

From ScummVM's `engines/twp`. Squirrel is vendored under `engines/twp/squirrel/`, and the engine talks to it only through Squirrel's ordinary embedding API.

**One VM, with the engine's functions as plain globals.** The engine opens the VM, registers Squirrel's string and math libraries, then its own (`vm.cpp`: `sqgame_register_syslib`, `_genlib`, `_objlib`, `_actorlib`, `_roomlib`, `_soundlib`). Each native is a C function bound to a global name: `regFunc(v, actorWalkTo, "actorWalkTo")`. No namespaces.

**Identity is a two-way link through `_id`.** Every engine `Object` and `Room` holds a handle to its Squirrel table (`HSQOBJECT _table`, `object.h:229`), and the table holds the engine's id (`setId` writes `_id`, `squtil.cpp:201`). A native gets the table, reads `_id`, and finds the C++ object: `sqactor` searches `g_twp->_actors` (`squtil.cpp:293`).

**Natives act on the live engine, at once,** through a global, `g_twp`:

```cpp
static SQInteger actorWalkTo(HSQUIRRELVM v) {
	Common::SharedPtr<Object> actor = sqactor(v, 2);
	...
	Object::walk(actor, obj);                     // the walk starts now
}

static SQInteger actorPosX(HSQUIRRELVM v) {
	Common::SharedPtr<Object> actor = sqactor(v, 2);
	sqpush(v, actor->_node->getPos().getX());     // read live, now
	return 1;
}
```

**The table is the object's data, read when needed.** The engine reads `name`, `defaultVerb`, `icon`, `flags` and `initState` from the table (`object.cpp:141`, `:295`, `:385`, `:411`; `twp.cpp:1461`). C++ keeps only runtime state: position, motors, animation.

**The engine calls scripts by name on their tables:** a room's `sqcall(_room->_table, "enter", door->_table)`, after checking how many parameters `enter` takes (`twp.cpp:1651-1658`); a verb's `sqcallfunc(result, noun1->_table, funcName, ...)` (`:273`); global hooks like `sqcall("onVerbClick")` (`:362`).

**Threads are Squirrel coroutines; waits are the engine's predicates.** `startthread` makes a Squirrel thread (`sq_newthread`), wrapped by a C++ `ThreadBase` the engine keeps in a list. `breakwhilewalking(actor)` pushes a `BreakWhileCond` task holding a C++ predicate, `ActorWalking(obj)`, onto `g_twp->_tasks`, and returns `SQ_SUSPEND_FLAG` to suspend the script (`syslib.cpp`, `breakwhilecond`). Each frame, every task checks its predicate and resumes its thread once it's false (`task.h`).

## What we share, and where we differ

Already the same as TWP:

- identity through `_id` on the script's table;
- the table as the object's data (`name`, `default_verb`, `default_costume`), read by the engine;
- the engine calling hooks by name (`_on_object_clicked`, a scene's `enter`);
- waits answered by the engine (`Zak.nativeWaitingFunction`, `Engine.Actor.stillWaiting`), since 2026-10-20.

The difference is in two places.

**1. Our natives can't see the game.** A Zak native gets Zak's `World` and its arguments, nothing else: Elm has no mutable global like `g_twp`. So every native that acts queues an effect, and every native that asks reads a copy:

- **actions** are string effects (`Zak.emitEffect "walk_to_object" [...]`), turned into `WorldChange`s by `Engine.toWorldChange` (over thirty patterns) and applied by `Main` at the start of the next frame;
- **queries** read state the engine copies onto every actor's table every frame (`Engine.Actor.refreshLiveState`, `stampActor`: `_position`, `_is_walking`, `_direction`, ...), reusing the tables in place since Zak has no garbage collection (`Engine.buildPointTable`);
- **the gap between the two**, since an action only lands next frame: `expectLiveState` writes the flag an action will produce right away, so `Actor.is_walking` right after `Actor.walk_to` isn't `false`;
- **scene changes are deferred:** `Scene.current()` only changes once `Main` applies `Scene.enter_from`, which is why the door autoclose can't belong to the new scene (`design/Cutscene.md`, "Open decisions"). TWP's `enterRoom` is synchronous.

**2. Zak's embedding API is narrow and curated; Squirrel's is low-level and complete.** A Squirrel native gets the raw VM: it can read and push any value, suspend its thread with a flag, create threads, read and write any table. Whatever the engine needed was already possible. Zak's public API offers only what was designed into it, so each new engine need has become a new API, designed, documented and tested in elm-zak before the engine could use it.

So the separation isn't the problem. TWP shows a separate language works. What's missing is the engine's state flowing through the natives, and an embedding API that doesn't need a new feature for each new need.

## The proposal: natives receive the game

TWP's natives reach the engine through a global. In Elm, the equivalent is threading the game state through every native call: Zak's world carries the host's game as a type parameter. Zak still knows nothing about what the game is.

A rough shape for elm-zak's public API:

```elm
type World game                                     -- the interpreter's state, plus the host's game

init : game -> List ( String, Native game ) -> World game
game : World game -> game
updateGame : (game -> game) -> World game -> World game

nativeFunction : (List Value -> World game -> Result Problem ( Value, World game )) -> Native game

nativeWaitingFunction : (List Value -> World game -> Result Problem ( game -> Bool, World game )) -> Native game
tick : Float -> World game -> ( List Error, World game )
```

What a native would look like:

```elm
walkTo : List Value -> World Game -> Result Problem ( Value, World Game )
walkTo args world =
    case args of
        [ actorValue, targetValue ] ->
            -- find both actors through their _id, as sqactor does, and start the walk now
            Ok ( Nil, Zak.updateGame (Game.walkTo actorId targetId) world )
        ...

position : List Value -> World Game -> Result Problem ( Value, World Game )
position args world =
    -- read the live actor in Zak.game world, as actorPosX does
```

A wait is TWP's `BreakWhileCond`: the native gives back a predicate on the game, `\g -> Game.isWalking actorId g`, and `tick` resumes the thread once it's `False`. No wait names, no strings, no `stillWaiting` dispatcher.

### What goes away

- the effect queue for actions, `Engine.toWorldChange`, and most `WorldChange` cases: natives change the game directly;
- the per-frame copies onto actor tables (`refreshLiveState`, `stampActor`) and the in-place table reuse they need;
- `expectLiveState`, and the one-frame gap between an action and the queries that see it;
- deferred scene changes: `Scene.enter_from` changes `Scene.current()` at once, as `enterRoom` does, which settles the door autoclose;
- string-named effects and waits: elm-zak's "Effects and waits named by strings" proposal (`design/Zak Public API.md` there) mostly becomes unnecessary. Logs stay effects.

### What stays

- Zak knows nothing about the game, and the engine only uses Zak's public API: the line between them stays where it is.
- Tables as the objects' data, `_id` identity, hooks called by name, thread owners.

### What it costs

- **elm-zak:** `World` and `Native` take the type parameter, and so does the interpreter's internal state. Its internal `Value` doesn't, since the function store keeps functions out of it (see the roadmap), which keeps the change much smaller than the typed-effects analysis feared.
- **The public `Value` must not take the parameter,** or `Actor` (which holds a `Value`) and the game (which holds actors) would need each other, a circular import Elm forbids. elm-zak's planned function store does this: `FunctionRef` holds an id instead of the function (`design/Zak Public API.md`, "Comparing functions crashes"). It becomes a prerequisite.
- **The engine:** the game's state (actors, scenes, sounds, camera) moves inside `Zak.World Game`, with `Main` keeping only what scripts never touch (UI, input, assets). Every native is rewritten from queuing an effect to changing the game. Large, but it can go one native at a time (below).
- **Behavior:** actions now land at once instead of next frame. Scripts that relied on the delay, if any, need checking. TWP behaves the new way, so it's a move toward the reference, not away from it.
- **Queries that return tables allocate.** With no garbage collection, `Actor.position` building a fresh `{ x, y }` on every call grows the heap. TWP's queries return numbers (`actorPosX`, `actorPosY`); we can do the same, or keep reusing one table per actor.

## Where this sits among the options

The question that started this was whether to merge Zak back into the engine. The options, from most discipline to least:

1. **As is:** a separate repo, Zak a general, publishable package.
2. **Separate, but Zak is the engine's language:** keep the repo and the line; drop the goal of being general and publishable.
3. **One repo, line enforced:** Zak moves in, but the engine may only import the public `Zak` module, never `Zak.Internal.*`, checked in the test run.
4. **Line dissolved:** the engine reaches into Zak's internals.
5. **TWP-like:** natives receive the game, as above.

5 is independent of where Zak lives: it works with 1, 2 or 3. It's the one that removes the workarounds, rather than the process cost, and it keeps the line the separation was meant to protect. 4 is the slippery slope, and 5 makes it unnecessary.

The test for any future gap stays the same: **would this make sense in Zak if the engine didn't exist?** A native receiving its host's state passes: any embedder with state would want it.

## Roadmap

### The line we keep

Every elm-zak change has to pass the test above: would it make sense in Zak if the engine didn't exist? Zak gets a generic `game` type parameter and never sees an engine type; the engine uses only the public `Zak` module.

Both repos stay on `twp` together while the work goes on: elm-adventure builds from `../elm-zak/src`, so once Phase A changes the API, switching only one repo back breaks the build.

### Phase A: elm-zak

1. **The function store.** Done (elm-zak `c01c83c`, 2026-10-21). `FunctionRef` wrapped the interpreter's own function value, closures included; it's now an id into a function heap, as `TableRef` is.
   - The public `Value` then stays free of the type parameter, which the engine needs: its actors and scenes hold a `Value`.
   - Comparing two functions stops crashing.
   - A closure allocates when it's created, as a table does. With no garbage collection, closures created in a loop grow the heap, as tables already do.
2. **The game parameter.** Done (elm-zak `48eb011`, 2026-10-21), named `game` since Zak is meant for games. The engine follows with its helpers written for any game (`Engine.actorId : World game -> ...`) and `Main` holding `Zak.World ()` until Phase B.1 gives it the `Game`.
   - `init : game -> List ( String, Native game ) -> World game`, plus `Zak.game` and `Zak.updateGame`.
   - `World`, `Native`, and the interpreter's internal state and functions take the parameter. Its values don't: since the function store, a `Value` holds no Elm function, so the parameter stops at the state, the function heap, threads and `Outcome`.
   - The standard library becomes polymorphic: its functions are written for any `game` (`State game -> ...`), so they work with every host's game and can't look inside it. That's signatures only, no logic: some 50 places in the standard-library modules, more in the interpreter.
3. **Waits as predicates.** Done (elm-zak `316c7fb`, 2026-10-21): the condition sees the whole `World game`, not only the game. In the engine, until Phase B.2, the actor waits' conditions read the flags `refreshLiveState` stamps right before `Zak.tick`; since B.2 they read the game. `nativeWaitingFunction` gives back a predicate instead of a named `Wait`, and `tick` checks it itself: the `Wait` type goes, and `tick` loses its extra argument. Whether the predicate gets the `game` or the whole `World game` is decided here (see "The pressure point").
4. **Effects stay,** for logs and for hosts that want a queue; the engine just stops using them for actions. elm-zak's typed-effects proposal ("Effects and waits named by strings") is superseded, and recorded as such. Done (elm-zak `f004995`, 2026-10-22): docs only, the API is unchanged. The package docs' examples change the game with `updateGame` instead of queuing an effect.
5. **Try Zak** uses `World ()`. The package docs and `design/Zak Public API.md` are updated. Done: Try Zak has used `World ()` since step 2.

### Phase B: the engine

**The layering** (decided 2026-10-21, in B.2). Elm forbids circular imports, so a native can only use modules below it, and a native inside a domain module (`Engine.Actor`, `Engine.Scene`) can't reach the others: an actor native can't reach the camera, a scene native can't reach the actors. So the natives move to a layer above every domain module, one module per Zak namespace, as TWP keeps `actorlib.cpp`, `roomlib.cpp`, `soundlib.cpp` and `syslib.cpp` on top of its engine's objects:

- `Engine.Natives.Actor`, `.Scene`, `.Sound`, `.Thread`, and `.Game` for the tables the game fills in (`Game`, with `Game.time()`, and `Inventory`; `.System` with a global `time()` until 2026-10-23; defining a character or a scene is `Actor.define`/`Scene.define` since 2026-10-22), as B.3 and B.4 move them up: one table per namespace, so none clashes. From there, any native can use the actors, scenes, camera, triggers and sounds together, so no operation that spans them, like `Scene.enter_from`, can be out of reach.
- `Engine.Natives.Shared`, next to them: what every native shares, as TWP's `squtil.h` (`sqactor`, `sqroom`): turning a script's argument into what it stands for (`actorArg`, `sceneArg`), and finding what the game holds for it (`gameActor`, `gameScene`).
- `Engine.Game`, below them all: the `Game` the scripts act on, and finding what it holds (`actor`, `updateActor`, `sceneOf`). Both were one module, `Engine.Script`, until 2026-10-22, when it was split so the natives' folder has no parent module above it. No operation on what an actor or a scene does: those stay in the domain modules, which the natives call. Rejected: operations on the `Game` itself (`Game.isWalking`, `Game.walkTo`), which would grow into one module doing everything for actors and scenes; and natives typed with extensible records (`{ game | actors : ... }`), which keep natives in their domain module but break on the first operation spanning several of them.
- The domain modules keep what an actor or a scene does, and lose their natives as Phase B moves them up.


1. **The game inside the world.** Done (2026-10-21): first in `Engine.Game`, which B.2 turned into `Engine.Script`, with the camera in it (back to `Engine.Game` since 2026-10-22, see above); `Main` holds `world : Zak.World Game` and reads and writes it through `game` and `updateGame`, and `Engine.Boot` keeps its signature until B.5. A `Game` type gathers what natives touch: `actors`, `scenes`, `currentActorId`, `triggers`, `fx`, `sounds`, the time, and the costume sizes, which natives need today through `actorSize model` and get computed once at start. `PlayingModel` keeps the UI and the assets (`inventory`, `verbMenu`, `drag`, the hover text, `consoleLogs`, the textures), and `world : Zak.World Game`. Natives still queue effects, so behavior doesn't change.
2. **Waits** become predicates on the game; `Engine.Actor.stillWaiting` goes. Done (2026-10-21): `Engine.Natives.Thread` holds the three waits, and their condition reads the actor in the game (`Game.actor`) with the domain's own question (`Motor.isWalking`, `Motor.isTalking`, `Actor.isAnimating`); an actor the game doesn't have ends the wait. The interim flags are gone from the waits.
3. **Queries.** Done (2026-10-21) for six of them: `position`, `facing`, `in_scene`, `in_trigger`, `use_position` and `is_interactive` read the actor in the game, in `Engine.Natives.Actor`, which now owns the `Actor` table and takes the natives that still queue an effect from `Engine.Actor.actionNatives`. `Engine.Script` (now `Engine.Natives.Shared`) gained `sceneArg` and `gameActor`: a question on an actor the game doesn't have is an error, as TWP's natives fail when `sqactor` finds none. Their fields left `stampActor`, and with them `buildPointTable` and `buildRectTable`. `Scene.enter_from`'s change in `Main` now puts the new scene and actors in the game before `enter` runs, as TWP's `enterRoom` does.
   - **Tables, not numbers.** `position` and `use_position` return a new table on every call. They're called on events, not every frame, as often as scripts already build `{ x, y }` literals for `walk_to`; and a table a script keeps no longer changes under it as the engine stamps it again. If a script ever needs a position every frame, the answer is in elm-zak (garbage collection, or a point value), not in splitting the API into `position_x` and `position_y`.
   - **Four wait for B.4.** `is_walking`, `is_talking`, `is_animating` and `state` stay stamped: scripts read them right after the action that changes them (`SheriffsOffice.zak` sets the radio's state, then copies `Actor.state` onto its image), and the action's effect only lands next frame. Each moves with its action in B.4, and `expectLiveState` goes with the last. `Scene.current()` stays stamped too, until `Scene.*` moves to `Engine.Natives.Scene`.
4. **Actions, one step at a time** (planned 2026-10-21). Each native changes the game itself, through the domain modules, instead of queuing an effect; its branch in `Main`'s `applyChangesHelp` (some 400 lines), its `WorldChange` case and its decoding in `toWorldChange` go. The four stamped questions move with their actions. A native can start Zak threads itself (elm-zak's `spawn` saves and restores the caller's owner, and a failure leaves the world as it was), so `enter_from` can run `exit` and `enter`. The steps, each committed and reviewed on its own:
   1. **Groundwork.** Done (2026-10-21): `Zak.log` (elm-zak `6c0ddaf`) lets a native log a warning in order with the script's own; the costume sizes are in the game (`costumeSizes`, `Game.actorSize`), so a native can size an actor and `set_costume` will change it at once, and `actor.costumeSize`, copied every frame, is gone; the frame's time (`lastFrameTime`) is set at the start of the frame, so what a native starts during it starts then (`soundTime` went); `Main`'s frame loop reads each actor from the game when its turn comes, since an earlier actor's `_on_actor_arrived` will change actors directly.
   2. **Definitions and global natives.** Done (2026-10-21), moved ahead of the setters: boot already calls them (`define_actor` hides layers and sets the hotspot right after `_create_actor`; the characters' `init`s, the Diner's use positions, `_add_undefined_object`), so the characters had to be in the game when that happens, and `Boot.attachAll` would have written its pre-boot copy of the actors back over whatever boot did to them. `Engine.Natives.System` (now `Engine.Natives.System`) took all of the old `Engine.Natives` module: `_create_actor` puts the character in the game at once (its id the one after the last character, so `_next_character_id` went), `time()` reads `gameTime` (`_time` and `setTime` went), and `_start_input_off`, `_register_global` and `_scenes` moved as they were. `define_scene` calls a new `_attach_scene(table)`, TWP's `defineRoom`: the scene gets its table, and each object table among its fields (by `_scene_id`) its object, with its `initial_state`, as it's defined. `Boot.attachAll`, `collectNested` and `applyInitialState` went; `Boot.run` runs `Boot.zak` and `main()`, and `Main` no longer writes actors and scenes back after boot.
   3. **Setters, animation and talking.** Done (2026-10-21): `face`, `lock_facing`/`unlock_facing`, `set_visible`, `set_interactive`, `set_hotspot`, `hide_layer`/`show_layer`, `use_walkbox_set`, `set_costume`, `set_offset`, `set_use_position`, `select`, `play_animation`, `set_state`, `say_line` and `shut_up` moved to `Engine.Natives.Actor` and change the actor in the game (`Engine.Game.updateActor`), with the same argument checks; `set_state`'s warning goes through `Zak.log`. `is_animating`, `state` and `is_talking` read the game, so `stampActor` keeps `_is_walking` only. Fifteen `WorldChange`s went with their branches in `applyChangesHelp`, and `Main`'s "Nothing happens." reply talks directly. Acting on an actor the game doesn't have is an error now. The scene change no longer writes back actors it read before `exit`: the arriving actor is placed on the game as `exit` left it, and the triggers are armed from the actors as `enter` left them. `select` still sets `_current_actor`, which `Actor.current()` and `enter_from` read until step 4.

   Reordered (2026-10-21): motion was next, but it can't act at once while `enter_from` still queues. A native that acts at once runs before whatever the same script queued earlier, and every door walks right after entering: `exit_scene_from_door` calls `Scene.enter_from(to)`, then `Actor.walk_forward` (the Coroner's Office's `entered_using`, `Actor.walk_to`). The step forward would be worked out in the old scene, from where the actor stood before the door, and the scene change would then move her to the new door with that walk still under way. So the scenes and the synchronous `enter_from` come first. The scenes have the same hazard the other way round (a walk queued before a walkbox change acting at once would use the new walkboxes), but no script calls `Scene.set_walkbox_enabled` after a walk.
   4. **Scenes.** Done (2026-10-21): `Engine.Natives.Scene` took the whole `Scene` table from `Engine.Scene`. `transition` and `flash` set `game.fx`; `enable_trigger` disables the trigger in `game.triggers`; `set_ambient_light`, `enable_light`, `set_layer_visible` and `set_walkbox_enabled` change `game.scenes`, the layer and walkbox warnings moving from `Main` into the natives (`Zak.log`). A scene argument must be a scene the game has (`Shared.gameScene`, as `gameActor`), so `isScene` and its read of `_scenes` went. `Scene.current()` gives the table of the game's current scene (`nil` for one no script defined), and `Actor.current()`, now in `Engine.Natives.Actor`, the selected actor's; before the first scene, or before `Actor.select`, they're an error, as TWP's `currentRoom` and `currentActor` are globals only `enterRoom` and `selectActor` set. `start_thread` and `enter_from` (moved, still queuing) go by the game's current scene and selected actor. `Scene.stampCurrent`, `_current_scene`, `_current_actor`, `Engine.reservedGlobal` and `Engine.currentActorId` went, with six `WorldChange`s and their branches. `SceneEnterFrom` now arms the triggers before `enter`, DeloresDev's order: armed after it, as before, they'd have undone a trigger `enter` disables at once.
   5. **`Scene.enter_from`, synchronous.** Done (2026-10-21): the native makes the whole change before the script's next line, in TWP's `enterRoom` order: the local sounds stop, the old scene's `exit` runs and its threads stop, the door's scene becomes current with the actor at the door facing away, the camera follows her, the triggers are armed, and the new scene's `enter` starts. An error in `exit` or `enter` is logged and the change goes on; a door in no scene is an error to the script. `exit` runs as a thread of the old scene, stopped with them right after, so it ends at its first wait, silently: an open issue (see "Open questions"). `Scene.runEnter`/`runExit` leave what they queue in the world, in order with the caller's effects. `SceneEnterFrom` and its branch in `Main` went; the screen size moved to `Engine.Camera` (`Camera.forScene`, from the scene's `pixelScale`); `Main` drops the hover text when a message ends in another scene. The door autoclose is the new scene's (`Scene.start_thread`), so a click no longer cancels it. Until sound acted at once (step 7), a local sound queued right before `enter_from` played on in the new scene.
   6. **Motion.** Done (2026-10-21): `walk_to`, `walk_forward`, `stop_walking` and `place_at` moved to `Engine.Natives.Actor` and act on the game; `is_walking` reads it. It was the last stamped flag: `expectLiveState`, `stampActor` and `refreshLiveState` went, and `Engine.Actor.actionNatives` with them, with six `WorldChange`s and their branches in `Main`. The walks use the walkboxes of the walker's own scene (`Game.sceneOf`, which `Main`'s floor click uses too). A walk to where the actor already stands is still a walk, with no steps: it ends on the next frame like any other, playing `"stand"`, turning to its facing and reporting the arrival through the motor, as TWP's `Object::walk` always starts a `WalkTo` motor (`object.cpp:818`) and `isWalking` holds while it runs; so `Main`'s arrival dispatch is the only caller of `_on_actor_arrived`. Unlike TWP, it doesn't play `"walk"` for that frame. Walking to, or placing onto, an object or actor the game doesn't have is an error.
   7. **Sound.** Done (2026-10-21): `Engine.Natives.Sound` took the `Sound` table; the sound table is in the game (`Game.soundTable`) and the handle counter in `Sounds`; `play`/`play_global`/`play_at`, `stop` and `finish` change `game.sounds` at once, at the frame's time, `is_playing` reads it, and `define` checks the game's table, warning through `Zak.log`. The hidden globals `_sounds_playing`, `_next_sound_handle` and `_sound_events` went, with `syncPlaying`, `markPlaying`, `markStopped`, `seedEvents`, `queuedSoundHandles` and the three sound `WorldChange`s. A local sound started right before `Scene.enter_from` now stops with the scene change. No native queues an effect any more: only `ScriptError` and `ScriptLog` are left for B.5.
5. **Cleanup.** Done (2026-10-21): `WorldChange`, `toWorldChange`, `applyChanges` and `pendingChanges` went. `Engine.call`, `startThread` and their global variants give back the world, a script's error logged in it (`Zak.log`), and `Main` drains the world's logs into the console after every message (`drainZakLogs`); `Boot.run` gives back the world. The guards that ignored a click or a drop while changes were pending went too, and with them the known flake where a click was dropped. The guide says changes are made at once. Phase B is done, and with Phase A's steps 4-5 (2026-10-22) Phase A too; Phase C is next.

### Phase C: back on track

`Thread.with_input_off` and cutscenes (`design/Cutscene.md`, phase 4, steps 3-4), rebuilt on the new model. Then both `twp` branches merge back, once the game plays through every ported puzzle (`design/Puzzle Dependencies.md`) and the tests pass.

1. **`Thread.with_input_off` in Elm.** Done (2026-10-22): a waiting native in `Engine.Natives.Thread` starts `body` under `Engine.inputOffThreadsOwner` and waits while that thread runs, through elm-zak's new `Zak.isThreadRunning` (`4d59f23`), the pressure point below. `_start_input_off` and the Zak half in `SystemHelpers.zak` went; the tests moved to `Test.Engine.Natives.Thread`.
2. **Cutscenes** (planned 2026-10-22). `Cutscene.run(body [, on_skip])` starts `body` under a cutscene owner and waits while that owner has threads, sharing its start-and-wait with `with_input_off`; a nested `run` is an error. Running is derived from the threads, as the input lock is, so the game holds only `on_skip` (`Game.cutsceneOnSkip`). `Cutscene.skip()` and ESC skip at once: the cutscene's threads stop, `on_skip` starts under the same owner, and the field is cleared, so a second skip is ignored; without `on_skip` there's no skip. The input lock covers the cutscene owner, and the inventory row is hidden. First use: the dance (`Diner.deloresDance`).
3. **Merge**, on the user's go-ahead.

### The pressure point

A wait whose predicate only gets the `game` can't ask about threads, and that's what the input lock needs: is this block of code still running? Either the predicate gets the whole `World game`, and a public `Zak.isThreadRunning` makes sense and stays general; or the engine tracks the thread in its game, duplicating what Zak already knows. The first is the better fit, to be decided in Phase A, step 3.

## Open questions

- **The game inside the world, or next to it?** The roadmap goes with inside (`Zak.game world`), the simplest for natives. Next to it (natives get `game` and `World` separately) would keep Zak's world smaller, but every call into Zak would then pass and return both.
- **Which effects stay?** Logs, surely. Sounds might: `Main` plays them through `elm-audio`, but the sounds playing could just as well be part of the game.
- **Merge or not.** Not for now: Zak stays a standalone repo and package (2026-10-21), and the roadmap tests how far that holds.
- **An `exit` that waits fails silently** (open since B.4.5, 2026-10-21). `exit` can't wait, as its scene is going away, but nothing says so any more: `Scene.runExit` runs it as one of the old scene's threads and stops them all right after, so a wait in `exit` just ends it there, and the rest of `exit` never runs. Before B.4.5, `Main` called it as a plain call, and a wait was an error ("a waiting call must be a statement on its own"). A plain call from inside `Scene.enter_from` would need to set the thread owner for `exit`'s threads and then set the caller's back, which the host can't read, so the threads the calling script starts after `enter_from` would get the wrong owner. Rejected: a new elm-zak `Zak.callAs owner fn args`, too much more thread machinery for this. Still wanted: an error for a waiting `exit`, without new thread API. No ported scene's `exit` waits.
