# Save Games

How this engine saves and restores a game in the browser's `localStorage`. DeloresDev has no save games, so this is designed from scratch, with TWP as the only reference. The first part covers what has to be saved and why the Zak world can't just be dumped. The second part is the design: TWP's approach, adapted ("option A"). The last part is the order of work. Phases 1 to 4, the engine data, the scripts' data, the load path and the browser side, are done; phase 5, the script audit, isn't yet.

**Sources:**
- TWP (`engines/twp` in ScummVM, master as of 2026-10-22), fetched with `gh`: `savegame.{h,cpp}`, `twp.cpp`, `syslib.cpp`, `callback.cpp`, `ggpack.cpp`, `object.cpp`, `resmanager.{h,cpp}`.
- TWP game scripts, `../Thimbleweed Park Game Data/Extracted`: `Boot.nut`, `Globals.nut`, `DefineActors.nut`, and the rooms' `postLoad`s.
- DeloresDev (`~/Projects/DeloresDev/Scripts`): `Helpers/Options.dinky` (its "Delete all progress and quit"), `Yacks/Natalie.yack`, `Rooms/Note.dinky` and `Rooms/Ending.dinky` (the turn-in, the ending and the two private prefs they write).
- This engine: `../elm-zak/src/Zak.elm`, `../elm-zak/src/Zak/Internal/{Runtime,Interpreter}.elm`, `src/Engine/Game.elm`, `src/Engine/{Actor,Scene,Trigger}.elm`, `src/Main.elm`, `src/Engine/SaveGame.elm`, `src/Engine/SaveGame/Zak.elm`, `Delores/*.zak`.

Points marked *(inferred)* are readings of the code, not something stated in it.

## Settled

- **No save is taken while input is off** (`Engine.Game.hasInputOffThreads`, a `Thread.with_input_off` block) **or during a cutscene.** This matches TWP's `_allowSaveGame && !_cutscene` (`twp.cpp:1374`). It also means a save never has to describe a half-run blocking script.
- **No save is taken while a yack is running.** Like a thread, a running yack holds a position in a dialog and maybe a waiting code block, and neither is saved (see "Yacks").
- **`src/SaveGame.elm` moves to `Engine.SaveGame`.** Everything outdated is dropped (see phase 1 in "Order of work").
- **Storage is `localStorage`, reached through a port pair.** `game.html` handles it, next to the existing `logToConsole` and `audioPort` ports.
- **One save, written at checkpoints the scripts choose** (2026-11-05). A script calls `Game.save()` where progress is worth keeping: every scene entered (`Game.on_entered_scene`, `Shared/SystemHelpers.zak`) and, in Delores, each good shot. Saving on every scene entry is to be reconsidered (decision 8). A scene change with the save takes no longer than one without, in the dev build. There are no slots and no save or load keys. A save screen with several slots and thumbnails may come later. See "Saving, step by step".
- **The save is restored when the page loads.** With none stored, a new game starts.
- **Restarting deletes the save.** The options dialog has a "Restart game" button: DeloresDev's "Delete all progress and quit" (`Options.dinky:362-397`), restarting instead of quitting, since a page can't quit. It deletes this game's save (no other `localStorage` entry) and reloads the page. For now it doesn't ask first: DeloresDev's confirmation would be a dialog on top of the options dialog, which is bad UX, so it waits for a better design. Scripts will get the same action as `Game.restart()` when a game's ending is ported; nothing needs it yet.
- **`game.html?new` skips the stored save,** for development: the new game then runs the debug scenario, if one is set. The save stays stored until the next checkpoint replaces it.
- **No sessions.** DeloresDev plays in sessions: the turn-in quits the game, and the next launch deals five new stories from two private prefs. That's Delores's own design, and this save is for any game, so here the turn-in deals the next five stories and play goes on (`design/Stories.md`). There's no prefs store.
- **Top-level `_` names aren't saved** (2026-11-05). In an included file they're private to it: its own working state, such as caches and sound handles, which a file can rename or rework without breaking saves. What a game must keep goes in a public name. Delores's six that held game state (`inventory`, `once_checks`, `photos_taken`, `completed_stories`, `active_stories`, `active_photos_taken`) lost their `_` for this. The risk is silent: state a script keeps in a `_` name is lost on a load, with no warning (see "What scripts must know").
- **A table's `_` fields aren't saved either, but `_key`** (2026-11-05, decision 5). They're the table's own working state: thread and sound handles (`_blink_thread`, `_radio_sid`), timers (`_check_again_at`), the action under way (`_exec`), and the engine's ids (`_id`, `_scene_id`). A table that comes from the boot keeps its booted ones. `_key` is a name: scripts set it on tables of their own and `Table.clone` copies it. For this, `_is_inventory` became `is_inventory` (photos made during play need it), and `Bathroom.water_sid` and the QuickiePal plant's `snapping_sound` became `_` fields.
- **Script edits don't reach old saves.** A save holds the scripts' data as it was, text and constants included (an object's `name`, its `*_desc` lines), so an edit shows only in a new game. During development, `?new` and the debug scenarios start from the edited scripts; after a release, `post_load` migrates what has to change. Diffing against the booted world, to save only what play changed, was considered and dropped as too complex for this case.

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
  "scenes": { "Bathroom": { "hiddenLayers": [], "disabledWalkboxes": [], "disabledTriggers": [], "ambient": "#ffffffff", "lights": { "1": true } } },
  "zak": {
    "characters": { "Delores": { "tried_door": true } },
    "objects": { "Bathroom": { "lightswitch": { "flipped": 3 } } },
    "scenes": { "Bathroom": { "has_power": true, "lightswitch": { "$ref": ["objects", "Bathroom", "lightswitch"] } } },
    "globals": {
      "Bathroom": { "$ref": ["scenes", "Bathroom"] },
      "hired_lenore_state": 1,
      "Items": { "glass": { "name": "glass", "_key": "glass" }, "photo": { "name": "photo", "_key": "photo" } },
      "inventory": { "Delores": [
        { "$ref": ["globals", "Items", "glass"] },
        { "name": "photo", "_key": "photo", "photo_of": "a map",
          "verb_look_at": { "$function": ["globals", "Items", "photo", "verb_look_at"] } }
      ] }
    }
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
| Each character and object | `position`, `direction`, `facingLock`, `animationRemap` when not empty (`Actor.remap_animations`), `visible`, `interactive`, `hotspot` (`Actor.set_hotspot`), `state`, `costume` (a character's, by its file's name), `hiddenLayers`, `usePlace` when `Fixed`, `offset`, `ignoresWalkboxes`, `useLighting` |
| Each character, too | `sceneId`, as a scene name |
| Each scene | `hiddenLayers`, `disabledWalkboxes`, `disabledTriggers` (optional: a save without it has none), `lighting.ambient`, which lights are on |
| The game | current scene, `currentActorId` (as a name), `gameTime` |
| Yacks | the once-flags (`onceFlags`); see "Yacks" below |

**Not saved**, because the boot or the scene entry rebuilds it:
- `motors` and `fastWalk` (an interrupted walk just stops), animation progress, `zOrder`, `zakBehavior`;
- `walkRegions`, rebuilt from `disabledWalkboxes`;
- the camera, which centers on the actor;
- `triggers`, the ones armed now, rearmed on every entry (`Trigger.arm`) but the scene's `disabledTriggers`;
- `fx` and `sounds`. Music comes back from the scene's `enter`, as in TWP;
- `soundTable` and `costumeSizes`, which are assets;
- `lastFrameTime`.

**Loading** (`Engine.SaveGame.apply`) lays each saved entry over the actor or scene the boot created. An object's state is set first, as `Actor.set_state` sets it, then the other fields, so a saved `interactive` wins over what a `"gone"` state turns off. An actor or object the save doesn't mention keeps its booted state. A name the game no longer has is logged as a warning and skipped, as TWP does for a missing object or room (`savegame.cpp:186-206`).

### Zak side: everything the scripts can reach (`Engine.SaveGame.Zak`)

**The roots,** in the order the walk starts from them, each keyed by name:
1. **The engine's tables:** the script table (`zakBehavior`) of each character, of each object (by scene, then name; not the ones scripts made) and of each scene. They come first so that each one is written at its own root, never somewhere a script happened to keep it. A load then always fills the very tables the engine holds. Without this, a global such as `Alias = Delores` that sorts before `Delores` would take Delores's table, and a load would put her data in a new table the engine doesn't know.
2. **The globals:** the world frame (`Zak.globals`, which leaves out the natives), except the `_` names the boot script itself defines.

A file's private `_` names aren't roots, and `Zak.globals` doesn't list them anyway (see "Settled").

**Saving** walks from the roots breadth-first, in sorted key order.
- **Numbers, strings, bools and nil** are written as they are, nil as `null`. A field set to nil stays a field.
- **Functions** are never written whole, since a function always comes from the scripts (decision 7).
  - **Where the walk first reaches one,** in a field or a global, it's skipped, and after a load that place holds the booted one. TWP does the same; its `postLoad`s reset function fields by hand (`DefineActors.nut:365-368`).
  - **Everywhere else** it's `{"$function": path}`, the path where the walk first reached it. So a copy of a booted table made during play, such as a photo (`Table.clone(Items.photo)`), comes back with the boot's verbs, edited ones included.
  - **An array item can't be that place,** since it can't be skipped. A function there is a `$function` reference when a field holds it too, else `null`, with a warning, since dropping it would shift the items after it.
- **A table or array** is written whole the first time the walk reaches it. Every later time it's written as `{"$ref": path}`, the path in the `zak` part of the save where it's written whole.
  - So shared references and cycles survive.
  - So does identity: the inventory's `[Items.glass]` is still `Items.glass`, which `Array.contains` needs.
  - Breadth-first gives each table its shortest path, so a table is written where it's defined (`Items.glass`), not somewhere deep inside the inventory.
  - The walk tells tables apart by `Zak.refId`, so it can keep the ones already met in a `Dict`. Checking a list instead wouldn't scale: every object in the scene files has a table, about 1000 in Delores.
- **A table's `_` fields are skipped, but `_key`** (`savedField`), as TWP skips every `_` key. They're the table's working state, and the engine's ids (`_id`, `_scene_id`), which the boot stamps again on its own tables and which shift when a scene is added. `_key` is a name, so it's saved: scripts set it on tables of their own (`define_inventory`, doors, drawers), and `Table.clone` copies it, so a photo taken during play keeps it.
- A table with a field named `$ref` or `$function` can't be told apart from a reference, so it doesn't come back right.

**Loading** runs in two passes over the freshly booted world.

1. **Values.** Each entry saved whole is placed at its path:
   - a table merges its fields into the table the boot put there, so its identity is kept: the engine and the scripts' closures still see it. A field the save doesn't have keeps its booted value (decision 3). If there's no table there, or the one there was already filled from another path (two names the boot gave one table, which play split), a new table takes the place;
   - an array is refilled in place, by the same rule. A table or array inside it merges into the booted item at the same position;
   - a plain value is set.
2. **References.** Each `$ref` is set to whatever its path holds after pass 1. A path only ever goes through what pass 1 placed, so their order doesn't matter. A `$function` is set the same way, but only where there's no function already, and only to a function:
   - a field the boot gave a function keeps it, even one a script changed during play. The place the walk first reaches isn't always where a function is defined: after `Diner.hot_dog.verb_look_at = Diner.burnt_look`, it reaches `burnt_look` first in the hot dog, whose own verb the boot puts back there, and `Diner.burnt_look` must keep its own;
   - so a function a script put during play in a place the walk reaches first, where the boot puts something else, is lost to the copies, with a warning. The boot's own places keep theirs.

What can't be placed is skipped, with a warning: a reference to a path the game doesn't have; a saved global that's a native now. A character, object or scene the game no longer has is skipped without one, since the engine side already warns about the name.

**Where it lives.** The walk and the merge use only elm-zak's public API, so they sit in the engine, in `Engine.SaveGame.Zak`, which `Engine.SaveGame` calls. Three additions to elm-zak made that possible:
- `Zak.newArray : List Value -> World game -> ( Value, World game )`;
- `Zak.setItems : List Value -> Value -> World game -> World game`, which refills an array in place;
- `Zak.refId : Value -> Maybe Int`, the same number for two references exactly when they're `==`.

### Yacks

A save must keep what the yacks remember (`design/Yack.md`). A yack has three kinds of state, and each one is saved differently.

**Once-flags (`[once]`, `[showonce]`, `[onceever]`, `[showonceever]`) are saved.** Without them, a reload offers every used-up choice again.
- TWP saves them under `dialog`, one string key per flag: the mode, the dialog name, the source line and the actor key, e.g. `#ChetAgentStreetDialog14reyes` (`savegame.cpp:884-903`, 528-546).
- Ours are typed engine state in `Game`, not a Zak global: `Conversation.onceFlags` (`Engine.Conversation`), for `Engine.SaveGame` to save in its own `yacks` section of the file. Only `[once]` and `[showonce]` exist; no yack uses the `ever` modes.
- **The key survives edits to the yack files, which TWP's doesn't.** A source line number shifts with every line added above it, and our files have no text ids (`SAY(12006, …)` is plain text). So the key is the yack's name, the actor's name, and the statement's label and position in that label (`Conversation.OnceKey`): editing a yack only moves the flags of the label edited.
- **Saved** (2026-11-05) as `onceFlags`, one `{ "yack", "actor", "label", "position" }` per flag. A load sets them in place of the boot's (`Conversation.restoreOnceFlags`) and drops, with a warning, a flag whose yack or label the game no longer has. The statements before a yack's first label are under the label `""`, which every yack has. The field is optional, so a save written before it reads as having no flags.

**`[temponce]` flags are not saved,** as in TWP (`savegame.cpp:909`). They last one conversation.

**`YACK(name)` variables** (`YACK(a_who_counter) <- 0`) are data the scripts set and test. Ours are plain Zak globals (`Delores/Globals.zak`), so the Zak walk saves them with everything else.

**A running yack is not saved** (settled). Like a thread, it holds a position inside a dialog and maybe a waiting code block, so no save is taken while one is running, as while input is off.

### Loading, step by step

`Engine.SaveGame.load` does steps 2 and 3, over the world `Engine.Boot.run` gives back.

1. Boot the scripts: `boot()` defines every actor and scene, **without starting a new game** (decision 1). The game is still in `Scene.void`.
2. Apply the saved engine data, then the saved Zak data (`apply`).
3. Enter the saved scene, without a door and without leaving another (`Engine.Game.enterCurrentScene`): the game has never been in it, so no `exit` runs. This runs its `enter` (the music, the scene's threads) and arms its triggers. The selected actor stays where the save put it. The camera snaps onto her and follows her when she's in that scene, as `Scene.show` does; on a close-up she isn't in, it's at the scene's center, and ESC still leads back to her. A save whose scene the game no longer has leaves the game in `Scene.void`, and enters nothing.

There's no load hook (decision 2), and no reseeding: `Main` seeds the random generator from the boot's time before `boot()` runs, and the saved sequence doesn't need to be resumed.

**Lost on purpose:** threads (`new_game()`'s continuation included), an action half-done, sounds, effects.

### Saving, step by step

1. **A script asks for a checkpoint** with `Game.save()`, which returns at once. A good shot is taken in the middle of a script, with input off, so saving on the spot would be refused, and a save taken then would miss whatever the script does after the call.
2. **The engine takes it at the first quiet frame:** none of `Engine.Game.hasInputOffThreads`, a cutscene, a running yack or `Scene.void`. Several requests before then make one save. The request is a flag in `Game`, not Zak state.
3. **Encode** the engine data and the Zak data into one JSON value. Log the warnings to the console.
4. **Store it** through the port (`writeSave`). `game.html` writes it to `localStorage` under the game's key, `scumm:save:` plus the game's folder (`scumm:save:Delores`), over the one before. Delores's is about 390 KB after the first photo, mostly the scene objects' tables: well inside a browser's 5 MB.

`Note.save_game` in the scripts is not this. In DeloresDev it's `saveGame`, which writes the completed stories as private prefs at the turn-in. There are no sessions here (see "Settled"), so it only moves the photographed stories into `completed_stories`, which this save keeps.

### What scripts must know

The scripts don't register or mark anything: whatever is reachable from a public global is saved, in any shape. What isn't:
- **Top-level `_` names, and a table's `_` fields but `_key`.** A file's private state and a table's working state start afresh on a load. Game state goes in a public name, or a public field of a table one reaches.
- **State inside running code.** A thread's local variables and the thread itself (a counter kept in a loop, a wandering character), and a variable only a closure sees. After a load, only what the scene's `enter` or `post_load` starts runs again.
- **Functions set at runtime.** A field a script switches to another function mid-game goes back to the one the boot gave it.
- **Numbers that point outside Zak:** a sound handle, a thread handle, an engine id. In a `_` field (`_radio_sid`, `_idle_thread`) they aren't saved. In a public field or name they come back as numbers that mean nothing, or worse, that name a new sound or thread (decision 5).
- **A function only tables made during play hold.** A copy of a booted table comes back with the boot's functions (a photo, `Table.clone(Items.photo)`, decision 7). But a function made during play, such as a closure built at runtime, and kept only in new tables has no place in the boot to come back from, and is lost.
- **Fields removed at runtime.** A field taken out with `Table.remove` comes back with its booted value (decision 3).

So the rule is: what must survive a load goes in a public global or a public field of a table, never only in a `_` name or field, a thread, a closure or a function swapped at runtime. And code that runs again on a load must be safe to run again: `boot()` runs on every load, so it only defines things, and starting a new game goes in `new_game()` (decision 1); the saved scene's `enter` runs again, so a first-time-only action checks a flag.

## Open decisions

1. **Boot without a new game.** Settled (2026-11-05). DeloresDev's `main()` defines everything and also starts a new game: it selects Delores, deals the stories (`Note.create_stories`, which is random), and runs the opening or a debug scenario. Loading needs only the first part, as TWP runs `Boot` and then loads instead of `start(1)`. So a game defines two functions:
   - **`boot()`**, which `Engine.Boot.run` calls on every start, a load included. It only defines.
   - **`new_game()`**, which `Engine.Boot.newGame` calls only when nothing is loaded. It starts the game, and has to enter a scene before it first waits.

   Both run as threads the game owns, and a missing one fails as `UndefinedName`. `main()` was renamed `boot()`, since it no longer starts the game. This leaves the parked "`main()` as a language concept" idea to Zak programs in general. ManiacMansion's `Boot.zak`, on the `maniac` branch, needs the same split when it's merged.
2. **Load hooks.** Settled (2026-11-05): none for now. TWP's `preLoad`/`postLoad` mostly repair state its saves get wrong; the music, the first case here, no longer needs one, since its variables are private `_` names a save doesn't keep, and the engine is to own the music anyway. A hook gets added when a real need shows up.
3. **Fields removed at runtime.**
   - Merging (TWP's way) keeps any booted field the save lacks. That's good for a field added by a newer script, wrong for one a script removed (`Table.remove`): it comes back after a load.
   - Exact restore fixes the second case but drops new defaults, which `post_load` would then have to set.
   - *Proposal:* merge, as TWP does. Revisit when a real case shows up (`_sounds_playing` holds sound handles, which are dead after a load anyway). Phase 2 merges.
4. **Slots and triggers.** Settled (2026-11-05): one save, written at the scripts' checkpoints and restored on page load, with a restart in the options dialog (see "Settled").
5. **Handles kept in table fields.** Settled (2026-11-05): a table's `_` fields aren't saved, but `_key` (see "Settled"). The engine numbers sounds from 1 on every boot, and Zak numbers threads the same way, so after a load a saved handle could name a live sound or thread; in `_` fields, they start afresh. The other option, saving the two counters so that a stale handle names nothing, needed Zak's thread counter, which a host can't reach, and still saved dead numbers.
7. **Functions of a table made during play.** Settled (2026-11-05). A photo is `Table.clone(Items.photo)`: a shallow copy, whose verbs are `Items.photo`'s own functions. On a load it's a new table, with no booted one to keep them. So the walk reaches functions too, and saves each place but the first as a reference to the first, `{"$function": ["globals", "Items", "photo", "verb_look_at"]}`, which a load resolves in the fresh boot (see the Zak side). A function where the walk first reaches it is still skipped, keeping the boot's. The marker isn't `$ref`, because a load puts the two back differently: a `$function` only goes where there's no function, and only as a function. Otherwise a function the walk first reached in a field the boot leaves `nil` would come back as `nil` everywhere, `Items.photo.verb_look_at` included. A function made during play and kept only in new tables stays lost.
6. **Yack once-flag keys.** Settled (2026-11-05): the yack's name, the actor's name, and the statement's label and its position there (`Conversation.OnceKey`). The yack files have no text ids, so there's no text-id key, and the mode isn't part of the key, since a statement has one.
8. **The scene-entry checkpoint.** Deferred (2026-11-05). `Game.on_entered_scene` (`Shared/SystemHelpers.zak`) calls `Game.save()` on every scene entered, and the save is taken at the first quiet frame after it, before the scene has settled. Two things come back wrong from it:
   - **A close-up.** `Scene.show` runs `Game.on_entered_scene` too, so the save has the close-up as its scene. A load runs only the close-up's `enter`, and drawn texts aren't saved. So the Assignment and the Book come back whole, since they draw in `enter`, but the Newspaper comes back blank: `Newspaper.show_article` draws its article after `Scene.show`. ESC still leads back to Delores's scene.
   - **The door Delores arrives at.** It closes behind her 0.1 s after the entry (`exit_scene_from_door`'s `autoclose`), so the save has it, and its other side, open, with "open" already its default verb: after a load, the first click on it does nothing visible.

   Neither is the engine's doing, nor the scenes': the save keeps what it finds, and the door and close-up scripts are DeloresDev's. The cause is where the scripts save. Placing `Game.save()` more deliberately, at moments where nothing is under way, avoids both. That's a design question for the scripts, left for later. Fixes for the symptoms alone, weighed and dropped:
   - skipping close-ups in `Game.on_entered_scene`: the scripts can't read `closeUp` without a new native (`Scene.is_close_up`) or `Actor.in_scene(Actor.current(), scene)`, and the "Read Note", "Read Newspaper" and "Read Book" debug scenarios would still save on their close-up, since the checkpoint reads the scene when it's taken;
   - drawing the Newspaper's article in `enter`, from a public field: convoluted, and it sets the Newspaper apart from the other close-ups;
   - keeping the arrival door's default verb at `verb_use` until it has closed: a hack in the door helpers, made and reverted.

## Order of work

Each phase ends with a review stop. On the feature branch, each phase is committed when it's done.

1. **`Engine.SaveGame`, engine data only. Done.**
   - `src/SaveGame.elm` became `Engine.SaveGame`. Its id-keyed actors, its skipping of actors with no scene, and its unused `thumbnailUrl` are gone.
   - It exposes `capture`, `apply` (which returns warnings), `encode` and `decode` (which refuses another `format`). `SaveGame` is opaque.
   - `Scene.rebuildWalkRegions` now holds the walk-region rebuild, which `Scene.enableWalkbox` uses too.
   - Tests (`tests/Test/Engine/SaveGame.elm`):
     - a played game comes back exactly;
     - `star1` in two scenes;
     - `"gone"` but interactive;
     - walk regions rebuilt;
     - warnings for unknown names;
     - another format refused;
     - a save without the optional fields.
   - Nothing in `Main` calls it yet.
2. **Zak data. Done.**
   - elm-zak gained `newArray`, `setItems` and `refId`, with tests. (`fileGlobals` and `setFileGlobal` came and went: top-level `_` names stopped being saved.)
   - `Engine.SaveGame.Zak` holds the walk and the two-pass load; `Engine.SaveGame` saves it as the file's `zak` part. `capture` and `apply` now take the world, and both return warnings.
   - Tests (`tests/Test/Engine/SaveGame/Zak.elm`), on a small game booted from Zak source with an included file:
     - what the scripts changed comes back: globals, and the engine's tables;
     - top-level `_` names aren't saved, a file's private ones and the main script's;
     - the inventory still holds `Items.glass`, and the file says so with a `$ref`;
     - a table that holds itself;
     - a function set at runtime comes back as the booted one;
     - the engine's tables stay the engine's, even with an alias that sorts first;
     - `_id` comes from the boot when the ids shift;
     - a `_key` a script set comes back on a table made during play, but not an engine id;
     - a field the save lacks keeps its booted value, and a table made at runtime comes back;
     - two names that shared a table at boot, and not when saved, come back as two tables;
     - an array refilled in place, seen by a closure that holds it;
     - a field set to nil;
     - a function in an array, with its warning.
3. **Load path. Done.**
   - The boot is split (decision 1): `Delores/Boot.zak` has `boot()` and `new_game()`, and `Main.startPlaying` runs `Boot.run`, then `Boot.newGame`.
   - `Engine.Game.enterCurrentScene` enters the current scene without leaving another, aiming the camera as `showScene` does.
   - `Engine.SaveGame.load` is the load sequence above. Nothing calls it yet: phase 4 does, with the stored save, and starts a new game if the save's scene can't be entered.
   - Tests: `new_game()` runs after `boot()` as a game thread, and a missing one fails (`tests/Test/Engine/Boot.elm`); a load enters the saved scene and runs no `exit`, the camera follows the selected actor, a close-up she isn't in can be left, and a save whose scene is gone stays in the void (`tests/Test/Engine/SaveGame/Zak.elm`).
4. **Browser. Done.**
   - `game.html` reads every `scumm:save:` entry before the app starts and passes them as flags, by game folder; `?new` passes none. Two ports write a save (`writeSave`) and delete it and reload (`restartGame`). Storage errors are console warnings.
   - `Main.loadOrStart`, after `Boot.run`: the stored save is loaded (`SaveGame.load`), or a new game starts, with a warning, when the save doesn't read (corrupt, another `format`) or its scene can't be entered.
   - `Game.save()` sets `Game.saveRequested`; `Main.takeCheckpoint` takes the save after any message once `Engine.Game.canSave` holds, and logs its warnings.
   - The options dialog's "Restart game", with no confirmation (see "Settled"). `Game.restart()` waits for an ending to need it.
   - One checkpoint: after a good shot (`Items.zak`'s `verb_take_photo`).
   - Tests: `Game.save()` sets the flag; no save is taken in the void, during an input-off block, a cutscene or a yack.
   - Checked in the browser (Chromium): a good shot writes the save; a reload brings Delores back where she stood, with the photo and the ticked story; `?new` starts a new game and keeps the save; a corrupt save gives a warning and a new game; "Restart game" deletes the save and starts anew.
   - Not saved, still: the options' volumes and text speed, which are preferences, not progress. They'd need a `localStorage` key of their own.
5. **Script audit.**
   - Done: the yack once-flags (step 0); a checkpoint on every scene entry; a table's `_` fields not saved, but `_key` (decision 5), with `is_inventory`, `_water_sid` and `_snapping_sound` renamed, a test, and a browser check that a save holds no `_` field but `_key`.
   - Done: a photo comes back with its verbs (decision 7). Tests: a copy comes back with the boot's functions, an edited one too; the file refers to them with `$function`; a field the boot gave a function keeps it; a function first reached where the boot puts `nil` leaves the boot's alone; a function in an array that a field holds too. Checked in the browser: a photo of the Nickel's map, saved and reloaded, says "It's a photo of a map.", and a scene change with the save is no slower.
   - Done: disabled triggers are kept in the scene (`Scene.disabledTriggers`), so they survive leaving it and a save (`design/Triggers.md`, "Decisions"). MainStreet's `WillieMeetTrigger` needed it: its disable used to last only until the scene was entered again. Tests: arming leaves a disabled trigger out; it stays disabled when its scene is entered again; one switched from another scene is switched when its scene is entered; an object that isn't a trigger gives a warning; the save keeps them, warns about a gone one, and reads a save without them. Checked in the browser: after meeting Willie and a good shot's save, a reload puts Delores back in his trigger, and he doesn't meet her again; from a save taken before the meeting, he does.
   - Deferred: what the scene-entry checkpoint saves before the scene has settled, a close-up and the door Delores arrives at (decision 8).
   - Done: the LIGHTS node of `design/Puzzle Dependencies.md`. The save keeps `Bathroom.has_power`, `lights_on` and `tried_switch`, the switch's state and the lit layer, and the Bathroom's `enter` relights it from the switch. Checked in the browser: a load into the lit Bathroom shows it lit, and its switch still works, though the boot starts with the power off.
   - Found: the door Delores arrives at is saved open, before it closes behind her (decision 8).
   - Done (2026-11-05): the audit of the scripts and of every scene.
     - **The scripts.** Every top-level `_` name is a function, a constant or a sound handle (the music's, which each scene's `music_pool` restarts). Every `_` field a script changes during play is working state: a thread or sound handle, a timer (`_check_again_at`), the verb under way (`_exec`), `_arrived_time`, `_dancing`. The progress flags are public globals (`Globals.zak`, `once_checks`, the stories). No scene's `enter` reads `from_door`, which a load leaves `nil`, and its first-visit flags are public fields (`Diner.first_time`). Every thread that keeps a scene going (signs, flickers, Dave, George, Leonard, the rats, the Sheriff's routines) belongs to its scene and is started by its `enter`, so a load restarts it as an entry does. The engine half keeps what every `Actor.*` and `Scene.*` native changes. Sounds started by a verb don't come back (the Bathroom faucet's water), as they don't on entering the scene again, in DeloresDev too (`Bathroom.dinky:188`, commented out).
     - **Every scene** with a script but the close-ups and the title cards, 15 of them: the game started in it, its entry save was kept, the page reloaded, and the save the load writes compared with it. None differs but in what its animation threads move (MainStreet's neon, George's walk, Dave, the Diner's `flame_spot`, the BookStore's rats), and no load logs an error. Rerun with progress: the Diner with the valve cranked comes back with its wild fireballs, and the Bank with Lenore hired comes back with her at the counter.
     - **Low risk, left:** a flashback (AStreet's Willie, MainStreet's green hydrant) flickers actors' visibility for 0.7 s and then restores it; a save taken in between keeps what it caught. Only a good shot's checkpoint could fall there, and its shot outlasts the flicker.
   - Open: the scene-entry checkpoint (decision 8).
   - `design/Puzzle Dependencies.md`: no puzzle step found that a load doesn't restore.

**Yack once-flags. Done** (step 0 of phase 5): `onceFlags` in the save file, `Conversation.restoreOnceFlags`, and tests in `tests/Test/Engine/SaveGame.elm` (they come back; a gone yack's or label's are dropped, with a warning). Checked in the browser: a spent `[once]` choice of Natalie's stays spent after a reload, and her `[temponce]` ones come back.
