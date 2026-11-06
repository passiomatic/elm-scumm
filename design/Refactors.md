# Light refactors

# Move `SaveGame.elm` into `SaveGame` folder

So the save game code it's grouped together.

## Merge `Game.costumes` and `Game.costumeSizes` into `Costume`

We know both at `Game.init` time: `Main` builds the sizes from the sprite sheets (`costumeSizes spriteSheetData costumes`) just before it calls `Game.init`. A costume sheet's frames all share one size (`SpriteSheet.sourceSize`), so the size is a costume's, and could be a field: `Costume { sheet, animations, size }`, filled in by `Main` before `Game.init`. `costumeSizes` and its lookup by sheet would go.

Issues:

- **Objects use `Costume` too, and a size means nothing for them.** A scene object's costume is its scene sheet with its own animations from the scene file (`Actor.sceneObject`), and a scene sheet's frames come in every size. Today `Game.actorSize` is zero for anything but a character, and that zero is what makes an object's position its feet (`Actor.anchorOffset`). With a size on every `Costume`, `sceneObject` and `temporaryObject` would have to store zero: a field that doesn't make sense for a kind. The way out is a size on a character's costume only, so a costume file and an object's art become two types.
- **The codec decodes costume files before the sprite sheets load**, so it would need a placeholder size, or decode into a record `Main` completes. `AnimationStudio` decodes costumes with the same codec.
- About ten literal `{ sheet = …, animations = … }` records in the tests and the source need the new field.
- Saves are unaffected: `Actor.save` names a character's costume by finding the equal one in `Game.costumes`, and the costume an actor wears is the one from that dictionary, size included.

What it buys: once an actor's costume knows its size, `Game.actorSize world actor` isn't needed, and the size argument goes from `Actor.absAnchor`, `resolveUsePlace`, `approach`, `walkTo`, `placeIntoScene`, `Camera.update` and the debug overlay's config: about 15 call sites. That's more than a light refactor, but it's where the value is.

To decide first: a size on every `Costume` (zero for objects), or on a character's costume only.

## Unify the scene's `ObjectKind` with `Actor.Kind`

Issues:

- **An import cycle.** `Engine.Actor` imports `Engine.Scene` (`Scene`, `ObjectEntry`, `SceneId`, …), so `Engine.Scene` can't use `Actor.Kind`.
- **They're different things.** `ObjectKind` is a label in the scene file; `Actor.Kind` carries each kind's runtime fields (a state, motors, a trigger's state), and is opaque on purpose. One type would mean undoing that, or moving the labels into a third module both import.
- **The one real mismatch is a name:** the file's `Default` is the actor's `Object`. Renaming it touches the 15 Delores scene files (`"kind": "Default"`), `scripts/convert_wimpy.py`, which writes it, and `SceneStudio`'s kind field and labels. The codec could also keep reading `"Default"`.

What could be unified for real: `ObjectEntry` shaped by kind, one variant per kind with only the fields it has (the table in `Engine.Scene`'s `ObjectKind` doc), instead of a record of `Maybe`s. The file would then have the actor kinds' shape. A bigger change, mostly in `SceneStudio` and the codec.

Proposal: the rename (`Default` → `Object`, the data files included) as the light refactor; the per-kind `ObjectEntry` as a separate decision.

# Just renaming

## `Actor.place_at` → `Actor.place`

`place` isn't a Zak keyword. Mechanical, but wide:

- 34 calls in the scripts (`Delores/`, `Shared/`), the Elm native (`placeAt`) and its tests, the guides (`Actor`, `Scene`, `Game`, `Cutscene`) and several design docs.
- **The `maniac` branch** has its own calls, in `ManiacMansion/` and in its copy of `Delores/`: renaming on `rework` breaks them at the next merge unless the branch is renamed in step.
- `Actor.placeIntoScene`, the Elm function behind it, can keep its name.

## `Motor.skipLine` → `Motor.skipSayLine`

Since the actor redesign, the engine calls `Actor.skipLine`, which wraps `Motor.skipLine`, and `Game.skipLines` skips every actor's in the scene on screen (`Main`'s `LinesSkipped`, the `.` key). Renaming only `Motor`'s leaves the others behind: rename all of them (`Actor.skipSayLine`, `Game.skipSayLines`, `SayLinesSkipped`), about 20 places in the source and the tests.
