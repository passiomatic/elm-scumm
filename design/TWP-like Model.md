# TWP-like Model

How TWP's engine and its Squirrel scripts work together, why ours keep hitting gaps where TWP's don't, and a proposal to bring ours closer to TWP while keeping Zak a separate language that knows nothing about the game. Written 2026-10-20, during the threads, input and cutscene work (`design/Cutscene.md`). Nothing here is decided.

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

- **elm-zak:** `World` and `Native` take the type parameter, and so does the interpreter's internal state, and with it its internal `Value`, since a native closes over the state. Mechanical, but it touches most of the package, as the typed-effects analysis found.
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

## Order of work, if adopted

1. **elm-zak: the function store.** `FunctionRef` becomes an id, so the public `Value` stays free of the type parameter. Useful on its own: it fixes comparing functions.
2. **elm-zak: the game parameter.** `World game`, `Native game`, `game`, `updateGame`, waits as predicates. The effect queue stays for logs, and for hosts that still want it.
3. **Engine: the game inside the world.** Move the state natives touch into a `Game` type held by `Zak.World Game`. Natives keep queuing effects for now, so behavior doesn't change.
4. **Engine: one native at a time,** from effect to direct change, starting with the queries (`position`, `is_walking`) and the waits, then the actions. Each step deletes its `WorldChange` case and its copied fields.
5. **Engine: clean up** `toWorldChange`, `refreshLiveState`, `stampActor` and `expectLiveState` once nothing uses them, and resolve the door autoclose.

The threads, input and cutscene work (`design/Cutscene.md`, phase 4, step 3 on) waits for this rewrite (decided 2026-10-20): `Thread.with_input_off` and cutscenes are revisited after it.

## Open questions

- **The game inside the world, or next to it?** Inside (`Zak.game world`) is the simplest for natives. Next to it (natives get `game` and `World` separately) keeps Zak's world smaller, but every call into Zak then passes and returns both.
- **Which effects stay?** Logs, surely. Sounds might: `Main` plays them through `elm-audio`, but the sounds playing could just as well be part of the game.
- **Merge or not.** Independent of this proposal, but it decides how many repos the work above spans.
