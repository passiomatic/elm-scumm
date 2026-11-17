# Save Games

How a game is saved to the browser's `localStorage` and restored from it, what scripts must know about it, and the issues and improvements still open.

## How it works

**One save per game,** under `scumm:save:` plus the game's folder (`scumm:save:delores`).
- `game.html` reads the saves before the app starts and passes them to Elm as flags. `Main.loadOrStart` loads the game's save. With none, or one that doesn't read (corrupt, another `format`), or one whose scene the game no longer has, it starts a new game; the last two with a warning.
- `game.html?new` skips the stored save, for development: the new game runs the debug scenario, if one is set. The save stays stored until the next checkpoint replaces it.
- The options dialog's "Restart game" deletes the save and reloads the page.
- Storage errors (a private window, blocked site data) are console warnings.

**Checkpoints.** A script calls `Game.save()` where progress is worth keeping. It sets `Game.saveRequested` and returns at once. `SaveGame.captureRequested` captures the save at the first quiet moment, and `Main.writeRequestedSave` writes it, when `Engine.Game.canSave` holds: no `Thread.with_input_off` block, no cutscene, no running yack, and not in `Scene.void`. Several requests before then make one save. Delores asks on every scene entered (`Game.on_entered_scene`, `delores/Boot.zak`) and after each good shot (`Items.zak`'s `verb_take_photo`). Its save is about 390 KB, and a scene change with the save takes no longer than one without, in the dev build.

**The boot is split in two** (`Engine.Boot`), so that a load can boot without starting a new game:
- `boot()` runs on every start, a load included. It only defines things.
- `new_game()` runs only when nothing is loaded. It starts the game, and has to enter a scene before it first waits.

Both run as threads the game owns; a missing one fails as `UndefinedName`.

**Loading** (`Engine.SaveGame.load`) runs over the world `boot()` leaves, still in `Scene.void`:
1. The engine part and then the scripts' part are laid over what the boot made (`apply`).
2. The saved scene is entered without a door and without leaving another (`Engine.Game.enterCurrentScene`): its `enter` runs and its triggers are armed; no `exit` runs. The camera snaps onto the selected actor and follows her when she's in that scene. On a close-up she isn't in, it's at the scene's center, and ESC leads back to her.

There's no load hook, and the random generator isn't reseeded.

### The file

```json
{
  "format": 1,
  "savedAt": 1792662000000,
  "gameTime": 812.4,
  "scene": "Bathroom",
  "actor": "Delores",
  "characters": { "Delores": { "scene": "Bathroom", "actor": { "position": { "x": 140, "y": 52 }, "...": "..." } } },
  "objects": { "Bathroom": { "lightswitch": { "state": "on", "...": "..." } } },
  "scenes": { "Bathroom": { "hiddenLayers": [], "disabledWalkboxes": [], "ambient": "#ffffffff", "lights": { "1": true } } },
  "onceFlags": [ { "yack": "Natalie", "actor": "Natalie", "label": "main", "position": 2 } ],
  "zak": {
    "characters": { "Delores": { "tried_door": true } },
    "objects": { "Bathroom": { "lightswitch": { "flipped": 3 } } },
    "scenes": { "Bathroom": { "has_power": true } },
    "globals": {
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

`format` is the file's version: another one is refused, with a warning. The optional fields (`actor`, `onceFlags`, a trigger's `triggerEnabled`, and the fields only some kinds of actor have) read as empty when absent, so older saves still load. A field this engine no longer writes is ignored: the scenes' `disabledTriggers` of the saves from before triggers kept their own state, whose triggers come back enabled.

### The engine part (`Engine.SaveGame`)

Everything is keyed by name, never by engine id, since ids shift when a scene is added: characters by name, objects by scene and name, scenes by name.

| Where | Fields |
|---|---|
| Each character and object | `position`, `direction`, `facingLock`, `animationRemap` when not empty, `visible`, `interactive`, `hotspot`, `state`, `costume` (a character's, by its file's name), `hiddenLayers`, `usePlace` when `Fixed`, `offset`, `ignoresWalkboxes`, `useLighting`; `visible`, `offset` and `useLighting` only for what's drawn, `interactive` and `usePlace` only for characters and objects, `hotspot` for them and triggers, `state` only for objects and props, `direction`, `facingLock`, `animationRemap`, `hiddenLayers` and `ignoresWalkboxes` only for characters, and a trigger's `triggerEnabled` (`Actor.Saved`, which `Actor.save` and `Actor.restore` capture and lay back) |
| Each character, too | its scene, by name |
| Each scene | `hiddenLayers`, `disabledWalkboxes`, the ambient light, which lights are on (`Scene.Saved`, which `Scene.save` and `Scene.restore` capture and lay back) |
| The game | the current scene, the selected actor (by name), `gameTime`, the yacks' once-flags |

Not saved, because the boot or the scene's entry rebuilds it: walks under way, animation progress, walk regions (rebuilt from `disabledWalkboxes`), the camera, whether the actor is inside a trigger (entering the scene puts her outside), effects, sounds and music (the scene's `enter` and `music_pool` start them again).

A load sets an object's state first, then its other fields, so a saved `interactive` wins over what a `"gone"` state turns off. Whatever the save doesn't mention keeps its booted value, and a name the game no longer has is skipped, with a warning.

**Yacks.** The `[once]` and `[showonce]` flags are saved as `onceFlags`, each keyed by the yack's name, the actor's name, and the statement's label and its position in that label (`Conversation.OnceKey`; the statements before a yack's first label are under `""`). Editing a yack only moves the flags of the label edited. A load drops, with a warning, a flag whose yack or label is gone. `[temponce]` flags aren't saved, and no save is taken while a yack runs.

### The scripts' part (`Engine.SaveGame.Zak`)

Everything the scripts can reach, written as values rather than as a heap, so that a save outlives an edit to the scripts.

- **The roots,** in this order: the script tables the engine holds for the characters, the objects and the scenes (`zakBehavior`), then the public globals. The engine's tables come first so that each is written at its own root, and a load fills the very tables the engine holds, even when a global that sorts before them refers to one.
- **The walk** goes breadth-first, in sorted key order. A table or an array is written whole where the walk first reaches it, and as `{"$ref": path}` everywhere else, so shared tables, cycles and identity survive: the inventory still holds `Items.glass` itself.
- **Functions** are never written. Where the walk first reaches one, in a field or a global, the boot puts it back. Everywhere else it's `{"$function": path}`, so a copy of a booted table made during play (a photo, `Table.clone(Items.photo)`) comes back with the boot's verbs, edited ones included. An array item is never that first place: a function there is a `$function` when a field holds it too, otherwise `null`, with a warning.
- **Not saved:** top-level `_` names, and a table's `_` fields but `_key`.

**Loading** runs in two passes over the booted world:
1. Each value written whole is placed at its path. A table merges into the one the boot put there, keeping its identity, and a field the save lacks keeps its booted value. An array is refilled in place. A new table or array takes the place when there's none, or when the one there was already filled from another path (two names the boot gave one table, which play split).
2. Each `$ref` gets what its path holds after the first pass. So does each `$function`, but only into a place that holds no function, and only as a function: a field the boot gave a function keeps it, since the place the walk first reached a function isn't always where it's defined.

What can't be placed is skipped, with a warning.

The walk and the merge use only elm-zak's public API, with three functions added for them: `Zak.newArray`, `Zak.setItems` (refills an array in place) and `Zak.refId`.

## What scripts must know

The scripts don't register or mark anything: whatever a public global reaches is saved, in any shape. What must survive a load goes in a public global or a public field of a table, never only in:
- a top-level `_` name, or a table's `_` field other than `_key`. Those are a file's or a table's working state (thread and sound handles, timers, the action under way, the engine's ids), and start afresh on a load;
- a thread's local variables, or a variable only a closure sees: after a load, only what the saved scene's `enter` starts runs again;
- a function swapped at runtime: a field the boot gave a function comes back with the boot's.

A sound or thread handle, or an engine id, goes in a `_` field: in a public one it comes back as a number that means nothing, or that names a new sound or thread.

Code that runs again on a load must be safe to run again. `boot()` only defines, so starting a game goes in `new_game()`. The saved scene's `enter` runs again, so a first-time-only action checks a public flag (`Diner.first_time`), and whatever the scene shows or keeps running is started from its `enter`.

## Known issues

1. **The scene-entry checkpoint saves before the scene has settled.** `Game.on_entered_scene` calls `Game.save()` on every scene entered, and the save is taken at the next quiet frame. Two things come back wrong:
   - **A close-up.** `Scene.show` runs `Game.on_entered_scene` too, so the save has the close-up as its scene. A load runs only the close-up's `enter`, and drawn texts aren't saved. The Assignment and the Book draw in `enter` and come back whole, but the Newspaper comes back blank: `Newspaper.show_article` draws its article after `Scene.show`. ESC still leads back to Delores's scene.
   - **The door Delores arrives at.** It closes behind her 0.1 s after the entry (`exit_scene_from_door`'s `autoclose`), so the save has it, and its other side, open, with "open" already its default verb: after a load, the first click on it does nothing visible.

   The cause is where the scripts save, not the engine or the scenes: placing `Game.save()` more deliberately, at moments where nothing is under way, avoids both. Fixes for the symptoms alone were weighed and dropped:
   - skipping close-ups in `Game.on_entered_scene`: the scripts can't read `closeUp` without a new native (`Scene.is_close_up`) or `Actor.in_scene(Actor.current(), scene)`, and the "Read Note", "Read Newspaper" and "Read Book" debug scenarios would still save on their close-up, since the checkpoint reads the scene when it's taken;
   - drawing the Newspaper's article in `enter`, from a public field: convoluted, and it sets the Newspaper apart from the other close-ups;
   - keeping the arrival door's default verb at `verb_use` until it has closed: a hack in the door helpers.
2. **A field removed at runtime comes back.** A load merges, so a field a script removed (`Table.remove`) comes back with its booted value. An exact restore would fix that, but would also drop the fields a newer script adds to old saves. To revisit when a real case shows up.
3. **Some functions are lost.** A function made during play (a closure built at runtime) and kept only in tables made during play has no place in the boot to come back from. A booted function that a script put, during play, in a place the walk reaches first, and where the boot puts something else, is lost to its copies, with a warning.
4. **Script edits don't reach old saves.** A save holds the scripts' data as it was, text and constants included (an object's `name`, its `*_desc` lines), so an edit shows only in a new game. During development, `?new` and the debug scenarios start from the edited scripts. Saving only what play changed, by diffing against the booted world, was weighed and dropped as too complex.
5. **Limits of the format.** A table with a field named `$ref` or `$function` reads back as a reference. An object a script moved to another scene would be looked for in its old one; no script moves one, only characters.
6. **A sound a verb started doesn't come back** after a load, as it doesn't when its scene is entered again: the Bathroom faucet's running water.
7. **A flashback caught by a save.** AStreet's Willie and MainStreet's green hydrant flashbacks flicker actors' visibility for 0.7 s, then restore it; a save taken in between keeps what it caught. Only a good shot's checkpoint could fall there, and the shot outlasts the flicker.

## Possible improvements

- **Considered checkpoints,** in place of one on every scene entry (issue 1).
- **A load hook,** when a real need shows up: to migrate old saves after a release, reading a version the game keeps in a global, or to set what a load can't restore.
- **Several saves:** a save screen with slots and thumbnails.
- **A confirmation for "Restart game".** It doesn't ask first, since a dialog on top of the options dialog is bad UX; it waits for a better design.
- **`Game.restart()`** for scripts, when a game's ending needs it.
- **The options' settings** (volumes, text speed) aren't kept: they're preferences, not progress, and need a `localStorage` key of their own (`design/Unimplemented.md`).
- **The module layout:** `Engine.SaveGame` sits beside an `Engine/SaveGame/` folder, to be reorganized now that saves work.
- **`maniac/Boot.zak`** (on the `maniac` branch) needs the `boot()`/`new_game()` split when it's merged.
- **The engine owning the music,** a separate piece of work. Today each scene's `enter` and `music_pool` start it again after a load.

## Code and tests

- `src/Engine/SaveGame.elm` (the file, the engine part, `load`), `src/Engine/SaveGame/Zak.elm` (the scripts' part), `src/Engine/Boot.elm`, `Engine.Game.canSave` and `enterCurrentScene`, `SaveGame.captureRequested`, `Main.loadOrStart` and `writeRequestedSave`, and `game.html` (the `writeSave` and `restartGame` ports).
- `tests/Test/Engine/SaveGame.elm`, `tests/Test/Engine/SaveGame/Zak.elm`, `tests/Test/Engine/Boot.elm`, and the `Game.save` tests in `tests/Test/Engine/Natives/Game.elm`.
