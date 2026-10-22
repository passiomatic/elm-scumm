# Save Games

How this engine saves and restores a game in the browser's `localStorage`. DeloresDev has no save games, so this is designed from scratch, with TWP as the only reference. The first part covers what has to be saved and why the Zak world can't just be dumped. The second part is the design: TWP's approach, adapted ("option A"). The last part is the order of work. Phase 1, the engine data, is done; the rest isn't yet.

**Sources:**
- TWP (`engines/twp` in ScummVM, master as of 2026-10-22), fetched with `gh`: `savegame.{h,cpp}`, `twp.cpp`, `syslib.cpp`, `callback.cpp`, `ggpack.cpp`, `object.cpp`, `resmanager.{h,cpp}`.
- TWP game scripts, `../Thimbleweed Park Game Data/Extracted`: `Boot.nut`, `Globals.nut`, `DefineActors.nut`, and the rooms' `postLoad`s.
- This engine: `../elm-zak/src/Zak.elm`, `../elm-zak/src/Zak/Internal/{Runtime,Interpreter}.elm`, `src/Engine/Game.elm`, `src/Engine/{Actor,Scene,Trigger}.elm`, `src/Main.elm`, `src/Engine/SaveGame.elm`, `Delores/*.zak`.

Points marked *(inferred)* are readings of the code, not something stated in it.

## Settled

- **Saving is refused while input is off** (`Engine.isInputLocked`, a `Thread.with_input_off` block) **and during a cutscene.** This matches TWP's `_allowSaveGame && !_cutscene` (`twp.cpp:1374`). It also means a save never has to describe a half-run blocking script.
- **Saving is refused while a yack is running.** Like a thread, a running yack holds a position in a dialog and maybe a waiting code block, and neither is saved (see "Yacks").
- **`src/SaveGame.elm` moves to `Engine.SaveGame`.** Everything outdated is dropped (see "What the old `SaveGame.elm` gets wrong").
- **Storage is `localStorage`, reached through a port pair.** `game.html` handles it, next to the existing `logToConsole` and `audioPort` ports.

## What a game is made of

`World Game` holds almost everything. Zak's world carries the engine's `Game` (`Engine.Game.Game`): the actors, the scenes (a zipper focused on the current scene), `currentActorId`, the camera, the triggers, the sounds and `gameTime`. Outside it, in `Main.PlayingModel`, are only the UI (hover text, verb menu, drag, inventory row), the console's logs and the loaded assets. None of that is saved.

### Why the world can't be dumped as it is

- **Threads are Elm closures.** A waiting thread keeps `resume : State -> Result …` (`Runtime.elm:270-300`), and a `Host` wait condition is an Elm function. There's no program counter or stack to write down. TWP doesn't save threads either.
- **Functions have no stable identity.** Natives are Elm functions. A Zak closure is an AST plus a chain of frame ids (`Runtime.elm:99-102`), with no name and no file.
- **There's no garbage collection.** Every call allocates a frame that's never freed (`Interpreter.elm:1752-1759`), so the heap only grows. `localStorage` holds about 5 MB.
- **The world is opaque.** A host can only walk from the globals (`Zak.globals`, `fields`, `items`). Variables captured by closures can't be reached.
- **The game points into the heap.** `Actor.zakBehavior` and `Scene.zakBehavior` are table references, so after a load they must still point at the right tables.
- **The random seed can't be read back.** It can only be set (`Zak.reseed`).

## How TWP does it

TWP saves data, never the VM (`savegame.cpp`).

- **What it saves** (`createSaveGame`, 1076-1095):
  - the root table `g`;
  - the script tables of every actor, object and room;
  - a few engine fields:
    - actors: costume, facing, position, room, hidden, use position;
    - objects: state, hidden, touchable;
    - the game: dialog once-flags, `addCallback` callbacks (by function name), inventory, `gameTime`, selected actor and current room.
- **How a value is written** (`tojson`, 737-760):
  - Only ints, floats, strings, null, arrays and tables are written. Functions and threads are dropped.
  - Keys starting with `_` are skipped (677).
  - A nested table that's an actor, object or room becomes a marker such as `{_actorKey: "ray"}` (700-724).
- **What it doesn't save:** threads, sounds, motors, the camera and verbs.
- **Loading:**
  1. The game boots as usual, then loads the save instead of starting a new game (`twp.cpp:1083-1096`).
  2. The saved values are merged over the freshly booted tables. A key the save doesn't have keeps its booted value (278-281, 595).
  3. The saved room is entered again by force (`twp.cpp:1738`), which runs its `enter` and so restarts its threads.
  4. Every object and actor gets a `postLoad`, then the root `postLoad()` runs.
- **The scripts depend on those hooks:**
  - `preLoad` sets defaults for keys that old saves lack (`Boot.nut:737-742`);
  - `postLoad`s close doors again and reapply costumes;
  - global threads are restarted by hand (`MansionEntry.nut:183-187`);
  - the root `postLoad` stops the music and migrates old saves by `SAVEBUILD` (`Boot.nut:769-800`).

## Design (option A: merge by path)

**In one sentence:** boot the game as usual, then overlay the saved data onto it, then enter the saved scene again.

Saves survive script edits and Pages deploys. A save holds values, not heap ids, so a changed script only shifts what the game itself decides to migrate. The alternative, snapshotting the heap by id, was rejected: any change to a script, a native or the boot order would break every save.

### The save file

One JSON object, under a key per game, so that `Delores/` and `ManiacMansion/` don't overwrite each other's saves:

```json
{
  "format": 1,
  "savedAt": 1792662000000,
  "gameTime": 812.4,
  "scene": "Bathroom",
  "actor": "Delores",
  "characters": { "Delores": { "scene": "Bathroom", "actor": { "position": { "x": 140, "y": 52 }, "direction": "Left", "...": "..." } } },
  "objects": { "Bathroom": { "lightswitch": { "state": "on", "...": "..." } } },
  "scenes": { "Bathroom": { "hiddenLayers": [], "hiddenWalkboxes": [], "ambient": "#ffffffff", "lights": { "1": true } } },
  "zak": {
    "hired_lenore_state": 1,
    "_inventory": { "Delores": [ { "$ref": ["Items", "glass"] } ] },
    "Bathroom": { "has_power": true, "tried_switch": true }
  }
}
```

- **`format`** is the engine's file version. A different `format` means the file is refused, with a warning.
- **The game's own version** (TWP's `SAVEBUILD`) is just a Zak global, saved with the rest. The game reads it in `post_load` to migrate old saves.

### Engine side: `Engine.SaveGame`

Everything is keyed by **name, never by engine id**. Ids depend on scene name order and on object order in the scene files (`Main.startPlaying`), so they shift when a scene is added.

- **Characters** are keyed by their name (`_key`, `Actor.name`).
- **Objects** are keyed by their scene (`sceneId`) plus their name. No scene file has two objects with the same name.
  - Only characters move between scenes in today's scripts (`Actor.place_at` is only ever called on characters), so an object's scene is the one it's loaded from.
  - **Known limit:** a script that moves an object to another scene would have its save look for it in the wrong scene.
- **Scenes** are keyed by `Scene.name`.

**What's saved:**

| Where | Fields |
|---|---|
| Each character and object | `position`, `direction`, `facingLock`, `visible`, `interactive`, `hotspot` (`Actor.set_hotspot`), `state`, `currentCostume`, `hiddenLayers`, `usePlace` when `Fixed`, `offset`, `ignoresWalkboxes`, `useLighting` |
| Each character, too | `sceneId`, as a scene name |
| Each scene | `hiddenLayers`, `hiddenWalkboxes`, `lighting.ambient`, which lights are on |
| The game | current scene, `currentActorId` (as a name), `gameTime` |
| Yacks (once yacks exist) | the once-flags; see "Yacks" below |

**Not saved**, because the boot or the scene entry rebuilds it:
- `motors` and `fastWalk` (an interrupted walk just stops), animation progress, `zOrder`, `zakBehavior`;
- `walkRegions`, rebuilt from `hiddenWalkboxes`;
- the camera, which centers on the actor;
- `triggers`, rearmed on every entry (`Trigger.arm`). This also means `Scene.disable_trigger` doesn't survive leaving the scene today, which looks like a separate bug;
- `fx` and `sounds`. Music comes back from the scene's `enter`, as in TWP;
- `soundTable` and `costumeSizes`, which are assets;
- `lastFrameTime`.

**Loading** (`Engine.SaveGame.apply`) lays each saved entry over the actor or scene the boot created. An object's state is set first, as `Actor.set_state` sets it, then the other fields, so a saved `interactive` wins over what a `"gone"` state turns off. An actor or object the save doesn't mention keeps its booted state. A name the game no longer has is logged as a warning and skipped, as TWP does for a missing object or room (`savegame.cpp:186-206`).

### Zak side: data reachable from the globals

**Saving** walks the world frame's globals (`Zak.globals`, which leaves out the natives' frame) breadth-first, in sorted key order.
- **Numbers, strings, bools** are written as they are.
- **Functions** are skipped. A function always comes from the scripts, so after a load the field holds the booted one. TWP does the same; its `postLoad`s reset function fields by hand (`DefineActors.nut:365-368`).
- **A table or array** is written by value the first time the walk reaches it. Every later time it's written as `{"$ref": path}`, the path where it was first written.
  - So shared references and cycles survive.
  - So does identity: the inventory's `[Items.glass]` is still `Items.glass`, which `Array.contains` needs.
  - Breadth-first gives each table its shortest path, so an actor is written at `Delores` and an object at `Diner.door`, not somewhere deep inside the inventory.
- **`_id`, `_key` and `_scene_id`** are skipped: they're stamped by the engine and always come from the boot. Other `_` fields are saved, because in Zak `_` means "private to the game" (`_inventory`, `_once_checks`), not "owned by the engine" as in TWP.
- **The engine-seeded `_scenes` global** is skipped.

**Loading** runs in two passes over the freshly booted world.

1. **Values.** Each by-value entry is merged at its path:
   - a table merges its fields into the table already there, so its identity is kept: `zakBehavior` and closures still see it. If nothing is there, the entry creates a new table;
   - an array has its contents replaced in place;
   - a plain value is set.
2. **References.** Each `$ref` is set to whatever its path holds after pass 1.

If a reference would replace a table that the engine holds in a `zakBehavior`, that's a broken save: it's logged, and that field is skipped.

**Where it lives.** The walk and the merge use the public API (`globals`, `fields`, `items`, `getField`, `setField`, `setGlobal`, `newTable`), so they sit in the engine, in `Engine.SaveGame`. elm-zak needs two small additions, because a host can't build or refill an array today:
- `Zak.newArray : List Value -> World game -> ( Value, World game )`;
- `Zak.setItems : List Value -> Value -> World game -> World game`, which refills an array in place.

### Yacks

Yacks aren't built yet (`design/Yack.md`), but a save must keep what they remember. A yack has three kinds of state, and each one is saved differently.

**Once-flags (`[once]`, `[showonce]`, `[onceever]`, `[showonceever]`) are saved.** Without them, a reload offers every used-up choice again.
- TWP saves them under `dialog`, one string key per flag: the mode, the dialog name, the source line and the actor key, e.g. `#ChetAgentStreetDialog14reyes` (`savegame.cpp:884-903`, 528-546).
- Following "engine features in Elm", they'd be typed engine state in `Game`, saved by `Engine.SaveGame` in their own `yacks` section of the file. They wouldn't be a Zak global.
- **The key must survive edits to the yack files, which TWP's doesn't.** A source line number shifts with every line added above it. Most Delores choices carry a text id (`SAY(12006, "…")`), which is stable. So the proposed key is: the mode, the dialog name, the text id, and the actor's name for the per-actor modes. A choice without a text id would fall back to its label plus its position in that label.
- This is a constraint on the yack design (recorded in `design/Yack.md`, section 7).

**`[temponce]` flags are not saved,** as in TWP (`savegame.cpp:909`). They last one conversation.

**`YACK(name)` variables** (`YACK(a_who_counter) <- 0`) are data the scripts set and test. If they live in a Zak table, the Zak walk saves them with everything else. If the yack runtime keeps them in Elm, they go in the `yacks` section next to the once-flags.

**A running yack is not saved** (settled). Like a thread, it holds a position inside a dialog and maybe a waiting code block, so saving is refused while one is running, as while input is off.

### Loading, step by step

1. Boot the scripts and define every actor and scene, **without starting a new game** (open decision 1).
2. Apply the saved engine data (`Engine.SaveGame`), then the saved Zak data.
3. Enter the saved scene, without a door. This runs its `enter` (the music, the scene's threads) and arms its triggers. The selected actor stays where the save put it. It replaces the ToDo "run Scene.enter for the scene just restored".
4. Center the camera on the selected actor.
5. Call the game's `post_load()` if it defines one (open decision 2).
6. Reseed the world's random generator from the current time. The saved sequence can't be resumed, and doesn't need to be.

**Lost on purpose:** threads (`main()`'s continuation included), an action half-done, sounds, effects.

### Saving, step by step

1. **Refuse** while `Engine.isInputLocked`, during a cutscene, while a yack is running, or in `Scene.void`. Log why to the console.
2. **Encode** the engine data and the Zak data into one JSON value.
3. **Store it** through the port. `game.html` writes it to `localStorage`, under the game's key.

`Note.save_game` in the scripts is not this. It's DeloresDev's "completed stories" private preference (`design/Stories.md`), a separate store that outlives a new game.

## Open decisions

1. **Boot without a new game.** `main()` currently defines everything and also starts a new game:
   - it deals the stories (`Note.create_stories`, which is random);
   - it runs the debug scenarios;
   - it enters the Diner.

   Loading needs only the first part, as TWP runs `Boot` and then loads instead of `start(1)`. *Proposal:* `main()` keeps defining everything, and the new-game part moves to a `new_game()` the engine calls after `main()` only when nothing is loaded. The "boot must enter a scene" check moves with it. This touches the parked "`main()` as a language concept" idea.
2. **`pre_load()`/`post_load()` hooks.** These are game-defined globals, called if present, as TWP's root ones are. Per-scene `post_load`s are probably not needed at first, since the scene's `enter` runs anyway. *Proposal:* only a global `post_load()`, added when the first script needs one.
3. **Fields removed at runtime.**
   - Merging (TWP's way) keeps any booted field the save lacks. That's good for a field added by a newer script, wrong for one a script removed (`Table.remove`): it comes back after a load.
   - Exact restore fixes the second case but drops new defaults, which `post_load` would then have to set.
   - *Proposal:* merge, as TWP does. Revisit when a real case shows up (`_sounds_playing` holds sound handles, which are dead after a load anyway).
4. **Slots and triggers.**
   - Option: one slot, saved and loaded with two keys (as the debug overlay's `d` key is), and loaded at boot when present.
   - Option: several slots and a save/load screen with thumbnails, which is UI work later.
   - *Proposal:* the first option.
5. **Sound handles kept in Zak** (`_music_sid`, `_ambient_sid`, `_room_music_sid`, `SoundHelpers.zak`) point at sounds that don't exist after a load. *Proposal:* `post_load` (or the scene's `enter`) resets them. Check each one in phase 5.
6. **Yack once-flag keys.** Proposed: dialog name, text id, mode and actor, with label plus position as the fallback (see "Yacks"). It's decided together with the yack runtime.

## Order of work

Each phase ends with a review stop. On the feature branch, each phase is committed when it's done.

1. **`Engine.SaveGame`, engine data only. Done.**
   - `src/SaveGame.elm` became `Engine.SaveGame`. Its id-keyed actors, its skipping of actors with no scene, and its unused `thumbnailUrl` are gone.
   - It exposes `capture`, `apply` (which returns warnings), `encode` and `decode` (which refuses another `format`). `SaveGame` is opaque.
   - `Scene.setHiddenWalkboxes` now holds the walk-region rebuild, which `Scene.setWalkboxVisible` uses too.
   - Tests (`tests/Test/Engine/SaveGame.elm`):
     - a played game comes back exactly;
     - `star1` in two scenes;
     - `"gone"` but interactive;
     - walk regions rebuilt;
     - warnings for unknown names;
     - another format refused;
     - a save without the optional fields.
   - Nothing in `Main` calls it yet.
2. **Zak data.**
   - Add `Zak.newArray` and `Zak.setItems` to elm-zak, with tests.
   - Add the breadth-first walk and the two-pass merge in `Engine.SaveGame`.
   - Add tests on a small world: a shared table, a cycle, an array of tables, functions kept, `_id`/`_key` kept, a reference that would replace a `zakBehavior` table.
3. **Load path.**
   - Split the boot (decision 1).
   - Enter a scene without a door.
   - Add the load sequence above, in Elm, behind a function `Main` can call.
   - Test it by loading a save built in a test from a booted world.
4. **Browser.**
   - Add the port pair and the `localStorage` handling in `game.html`, keyed per game.
   - Add the save and load keys (decision 4), refusing to save while input is off.
   - At boot, read the save before the Elm app starts, as SceneStudio and AnimationStudio already do with their `localStorage` flags.
   - Handle a bad save: a corrupt one, or another `format`. Log a warning and start a new game.
5. **Script audit.**
   - Play through the debug scenarios (`DEBUG_SCENARIO`), saving and loading at each step.
   - Fix what doesn't come back: sound handles, doors, anything that needs a `post_load`.
   - Update `design/Puzzle Dependencies.md` if saving shows a puzzle step that doesn't restore.

**When yacks land** (not a phase here; part of the yack work): once phase 1 is in, the yack runtime adds its once-flags (and `YACK()` variables, if it keeps them in Elm) as a `yacks` section of the save file. It gets its own codec in `Engine.SaveGame` and a round-trip test, and saving is refused while a yack is running.
