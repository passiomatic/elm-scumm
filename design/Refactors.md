# Light refactors

# Move `SaveGame.elm` into `SaveGame` folder

So the save game code it's grouped together.

## Unify the scene's `ObjectKind` with `Actor.Kind`

Issues:

- **An import cycle.** `Engine.Actor` imports `Engine.Scene` (`Scene`, `ObjectEntry`, `SceneId`, …), so `Engine.Scene` can't use `Actor.Kind`.
- **They're different things.** `ObjectKind` is a label in the scene file; `Actor.Kind` carries each kind's runtime fields (a state, motors, a trigger's state), and is opaque on purpose. One type would mean undoing that, or moving the labels into a third module both import.
- **The one real mismatch is a name:** the file's `Default` is the actor's `Object`. Renaming it touches the 15 Delores scene files (`"kind": "Default"`), `scripts/convert_wimpy.py`, which writes it, and `SceneStudio`'s kind field and labels. The codec could also keep reading `"Default"`.

What could be unified for real: `ObjectEntry` shaped by kind, one variant per kind with only the fields it has (the table in `Engine.Scene`'s `ObjectKind` doc), instead of a record of `Maybe`s. The file would then have the actor kinds' shape. A bigger change, mostly in `SceneStudio` and the codec.

Proposal: the rename (`Default` → `Object`, the data files included) as the light refactor; the per-kind `ObjectEntry` as a separate decision.

# Just renaming

## `find` for searches, not for lookups

The rule: `find…` names a function that searches a collection for a match (the first, or the best) and gives a `Maybe`. A lookup by key, `Dict.get`'s kind, isn't a search and isn't a `find`.

Already right: `Actor.findAt`, `Animation.find`, `Scene.find` (a scan of the `Zipper`, not a lookup), `Pathfinding.findPath`, `Game.findActorAt`.

Searches to rename:

| Now | To | What it does |
|---|---|---|
| `Pathfinding.regionOf` | `findRegion` | the region holding a point, or else the nearest one (5 uses) |
| `Ui.Inventory.hitTest` | `findSlotAt` | the inventory slot under a point |
| `Main.firstFailure` | `findFailure` | the first asset that failed to load |
| `SceneStudio.smallestObjectAt` | `findObjectAt` | the smallest object under the cursor |

Lookups named as searches:

- `Game.findActor id game` is `Dict.get id game.actors` (27 uses): `Game.getActor`, after `Dict.get`. `Game.actor` would read better, but `actor` is the commonest local name, so it would shadow everywhere.
- `Actor.get id dict` is `Dict.get` again (4 uses, Camera and Main): drop it, the callers use `Dict.get`, or `Game.getActor` where they have the game.

Left alone:

- `Animation.resolve`: a search with a fallback (the name, else the name with the facing's suffix), which "resolve" says better.
- The `…At` and `…Of` functions that compute rather than search: `Lighting.tintAt`, `Animation.frameAt`, `Scene.scaleAt`, `Sound.endsAt`, `idOf` and the like.
- `Natives.Shared.gameActor` and `gameScene`: they check a script's argument, and give a `Result`.
- Inline scans inside a function (`Natives.Scene.define` finding a scene by name, `SaveGame.applySelection`): nothing named to rename.

To decide: `Callback.find` reads a handler field (`Zak.getField`), so by the rule it's a lookup. It was named with `Callback.run` and `query`, where "find" reads as "is there a handler?".

## `Motor.skipLine` → `Motor.skipSayLine`

Since the actor redesign, the engine calls `Actor.skipLine`, which wraps `Motor.skipLine`, and `Game.skipLines` skips every actor's in the scene on screen (`Main`'s `LinesSkipped`, the `.` key). Renaming only `Motor`'s leaves the others behind: rename all of them (`Actor.skipSayLine`, `Game.skipSayLines`, `SayLinesSkipped`), about 20 places in the source and the tests.
