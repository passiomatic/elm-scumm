# Unimplemented

What we know is missing or wrong:

- **Issues** are known bugs: something the engine does wrong today.
- **Unimplemented** is the to-do list: features of DeloresDev (or TWP) the engine doesn't have yet, highest priority first. Each one's priority says why: **high** when ported content can't be finished without it, **medium** when it shows in play, **low** when it barely does.

Each entry says what DeloresDev (and TWP, when it differs) does, what our engine does instead, and what fixing or implementing it would take.

Once work on an entry starts, its design goes in its own design doc.

## Issues

### Turning an actor mid-animation

**What it is.** In TWP, turning an actor (`Object::setFacing`, `object.cpp:481-489`) plays its current animation again in the new direction: `play` tries the name as it is, then with the direction's suffix (`_front`, `_back`, `_right`, used flipped for left). If neither exists, nothing new is played, so the actor keeps showing the animation it had (`object.cpp:157-187`). A turn between left and right doesn't even replay: it only flips.

**Where Delores hits it.** Sandy's water (`Yacks/Sandy.yack`, `water`): Delores drinks facing back (`drinking_end` resolves to `drinking_end_back`), then turns right (`Actor.face(Delores, RIGHT)`, DeloresDev's `actorTurnTo(delores, DIR_RIGHT)`). Her costume has no `drinking_end_right`.

**What we do.** `Engine.Actor` keeps only the animation's name and resolves it for the direction the actor is shown in, every frame (`Engine.Animation.resolve`). After the turn, `drinking_end` resolves to nothing, so nothing is drawn: Delores is invisible until something plays another animation, such as her next walk.

**What it takes.** When a turn leaves the current animation with nothing to show in the new direction, the actor keeps showing what it showed before, as TWP does. Either the turn (`Actor.face`, and every other place that changes the shown direction) checks the costume and keeps the old direction for the animation, or the actor remembers the direction its animation was last resolved in and draws with that one when the new direction has none. Tests for a turn to a direction the animation has, and to one it lacks. Sandy's yack stays as DeloresDev wrote it.

### Say lines run off the screen

**What it is.** TWP keeps a talking actor's line inside the screen (`Talking::say`, `motor.cpp`). DeloresDev's `_startSayline` never has the problem: it puts every line near the top of the screen, centered.

**Where Delores hits it.** An actor near the edge of the view with a long line. Natalie, at her typewriter on the Nickel's left edge: "We've got a deadline, so no dilly-dallying." loses its first words past the left edge.

**What we do.** `Engine.Ui.SayLine` centers the line above the actor's hotspot, as TWP does, and `.say-line` (`Misc/app.css`) shifts it left by half its width, with nothing keeping it on screen. Its doc comment notes it as not ported yet.

**What it takes.** The line's width, which only the browser knows: the line is HTML text. Either CSS keeps it inside the view (for example, a wrapper as wide as the view, with the line placed inside it and clamped at both edges), or Elm learns the width (a measurement through a port, or the font's metrics) and clamps the position itself, as TWP does.

### A yack code block that fails after waiting

**What it is.** A code block in a `.yack` file runs as a thread, and the conversation waits for it to end (`design/Yack.md`, section 8, "Running").

**What we do.** An error before the block's first wait ends the conversation, naming the yack and its line. An error after a wait is dropped by `Zak.tick`, and `Main.tickZak` logs it with the `.yack` line but not the file name: a thread's error carries no file. The conversation then carries on as if the block had ended, since `Zak.isThreadRunning` can't tell a failure from an end.

**What it takes.** `Zak` saying which thread failed, so the runner can name the yack and end the conversation, as it does for an error before the first wait.

### `Thread.join` can resolve a frame late

**What it is.** `Thread.join` suspends a thread until another one ends.

**What we do.** `Zak.tick` resumes threads in one pass, in the order they were created. A joining thread created before the thread it joins is checked before that thread ends in the same pass, so it resumes one frame later than it could. It never stalls. elm-zak documents it in `Zak.Internal.Interpreter`'s `tick`.

**What it takes.** Resolving the time-based waits first, then checking every join against the threads that are left, until nothing changes within the tick. Nothing ported depends on it: DeloresDev's own `threadrunning` is only ever a check inside an `if`, never a wait.

### Walking to a character with no use position

**What it is.** TWP walks an actor to a character (`Object::walk`, `object.cpp:839-870`) and stops short of it, 30 px to the side or 15 px above or below, depending on where it comes from. DeloresDev's verbs walk to the noun itself (`execSentence`, `SystemHelpers.dinky:705-709`, `actorWalkTo(actor, noun1)`), so every verb on a character gets that distance.

**Where Delores hits it.** The Sheriff, the only character Delores talks to who has no use position (DeloresDev never gives him one, `actorUsePos`). Talking to him, Delores walks onto his feet, behind his desk, and stands overlapping him.

**What we do.** `Engine.Actor.approach` stops short as TWP does, but only when `Actor.walk_to` is given the character. `exec_sentence` (`SystemHelpers.zak`) walks to `Actor.use_position(place)` as a point, which for a character with no use position set is its own feet.

**What it takes.** `exec_sentence` walking to the noun itself (`Actor.walk_to(actor, place)`), so the engine picks the use position or the approach, and checking that the verb still runs on arrival (`Game.on_actor_arrived`) and faces the use direction.

## Unimplemented

### An object's use position to an arbitrary point

**Priority: medium.** Every door the Maniac Mansion port touches needs its own per-room JSON edit instead of a script-level fix (`design/Maniac.md`).

**What it is.** `Actor.set_use_position(actor, target)` is a real native, but `target` must already be a real actor/object the game has (`Engine.Natives.Shared.gameActor`): it **copies** a use position from another object already placed in the scene's own JSON — a `Spot`, in DeloresDev's own naming (`Diner.daveTalkSpot`, `AStreet.LenoreTalkSpot`, PostOffice's `tape`, …) — it doesn't **set** one to a literal `{x, y}`. `Actor.usePlace` (`src/Engine/Actor.elm`) otherwise comes from the scene's JSON once, at load, and nothing else writes it after.

**Where Maniac hits it.** Room24's hatch: AGS's own door helper never trusts a door hotspot's generic walk-to field either — it hardcodes its own real coordinate (cross-checked against Room22's reciprocal door call back to Room24) — so the ported door needed a coordinate correction. Fixed for now by editing `Room24.json` directly; every other door the port touches will hit the same wall.

**What we do.** Nothing beyond the copy-from-another-object path above: there's no native, and no script-level way, to set `use_position` to a point the script computes or hardcodes itself.

**What it takes.** Either a native taking a literal point (`Actor.set_use_position(actor, { x = ..., y = ... })`, alongside the existing object-copying form), or — no engine change — a documented convention of adding a small placeholder `Spot` object to a scene's JSON wherever a script needs to redirect a use position, the same way DeloresDev's talk spots already work. Settling which one is still open.

### Specks of dust (`createObject`)

**Priority: high.** The ending needs it.

**What it is.** One speck of dust lies in each scene, for Natalie's `cleaning_up` story ("Story about allergies"). DeloresDev makes it on every scene entry (`createSpeckOfDust`, `Helpers/DustHelpers.dinky:46-75`): the last stage of `_enterRoom`, skipped for close-ups (`SystemHelpers.dinky:383`), and the door exit (`:1157`). A scene with `no_speck_of_dust` never has one: only the Bathroom sets it. The spot is random, in the upper half of the scene, clamped into the selected actor's walkbox, and retried up to 10 times until no object is there. The scene keeps it in `_speck_of_dust_pos` for 5 minutes of game time (`_speck_expire_time`), then rolls a new one.

The speck is an object made at runtime (`_create_dust`, `:9-44`): `createObject("Inventory", "speck_of_dust_room")`, drawn at half alpha, with a small hotspot and a low reach. Its first default verb is look at, then pick up. In a dark scene it's called "something" and both verbs say it's too dark. Picking it up hides it, gives Delores the `specksOfDust` item the first time, and counts it (`Inventory.dinky:651-686`): the count sets the item's name and icon (`speck_of_dust_1` to `_10`). Photographing the item for the active `cleaning_up` story needs 10 specks (`SETTING(specks_of_dust_complete)`, `Settings.dinky:58`).

**Where Delores uses it.** Every scene but the Bathroom. It isn't optional: the ending needs all 30 stories turned in (`Natalie.yack:147`, `Note.totalLeftToTurnin() == 0`), `cleaning_up` is one of them, and the session that assigns it can't be turned in without its photo (`Note.isDone()`). It comes up in a later session: the story list is in order of difficulty and `cleaning_up` is about 20th.

**What we do.** Nothing. The sprites are in `SpriteSheets/Inventory.json`, `Bathroom.zak` notes `no_speck_of_dust` as unported, and the puzzle chart has it as `DUST` (`design/Puzzle Dependencies.md`).

**What it takes.** The item and the story check are Zak only: an item's name and icon can already be functions (`design/Inventory.md`). The spawn fits `Game.on_entered_scene`, with `Game.time()` for the expiry, `Random.number` for the spot and `Actor.in_scene` for the selected actor. The hotspot, use position, interactive flag and hiding map to `Actor.set_hotspot`, `Actor.set_use_position`, `Actor.set_interactive` and `Actor.hide`. Natives that are missing:

| DeloresDev | What it does | What we have |
|---|---|---|
| `createObject(sheet, image)` | a new object in the current scene, drawn with a frame of any sprite sheet | nothing: objects come only from the scene's JSON (`Actor.objectActors`), drawn from their own `animations` |
| `objectAlpha(object, alpha)` | the object's opacity | nothing: actors have no alpha |
| `roomSize(room)` | the scene's size | nothing in Zak |
| `clampInWalkbox(actor, pos)` | the closest point inside the actor's walkboxes | `Walkbox.clampToWalkable`, Elm only |
| `findObjectAt(pos)` | the object at a point | `Actor.findAt`, Elm only (the hover's hit-test) |

To settle with `createObject`: what becomes of a created object when its scene is left (DeloresDev makes a new speck on every entry, so it must not pile up), and how a created object is saved.

DeloresDev's own code has a slip: when all 10 tries land on an object, `createSpeckOfDust` hides `dust` (`DustHelpers.dinky:63`), a local of `_create_dust` that doesn't exist there. The port just makes no speck for that visit.

### Objects on parallax layers

**Priority: medium.** The stars of eight scenes scroll with the scene instead of the sky, and the Vista's distant buildings are drawn and clicked in the wrong place.

**What it is.** A scene's `layers` each have a `parallax` factor and a `zsort`, and the layer's `zsort` number is also its id. An object's `layer` field puts the object on one of them: `layer: 2` is the sky (`parallax: 0.25`), so the object scrolls with the sky instead of with the scene. Scripts can also move an object at runtime: DeloresDev's `objectAttachToLayer(object, layer)` (its scripts never call it), TWP's `objectParallaxLayer(obj, zsort)` (`objlib.cpp:595`). TWP's data has no `layer` field: every object starts on layer 0 (`room.cpp:336`).

**Where Delores uses it.**

| Scene | Objects with a `layer` |
|---|---|
| MainStreet, AStreet, BookStore, QuickiePalOutside | stars on the sky layer (78, 53, 51, 28) |
| Bank, Diner, Nickel, SheriffsOffice | stars on the sky layer (2 to 5 each) |
| Vista | 12 buildings in the distance (hotel, circus, mansion, radio tower…) on layer 2 |
| QuickiePal | `rat` and `pillowBearComic` on layer −1 (`foreground_shelves`, `parallax: 1`, so only their drawing order changes) |

**What we do.** `ObjectEntry.layer` is decoded and saved back, and nothing reads it. Scene layers do scroll with their parallax (`Scene.layerEntity`'s vertex shader, `position - cameraOffset * parallax`), but every object is drawn as an actor through `Sprite.toEntity`, whose shader has the same `parallax` uniform fixed at `1`, and is sorted among the other actors instead of inside its layer.

**What it takes.**

- The actor keeps its object's layer, and `Actor.toEntity` passes that layer's parallax to `Sprite.toEntity` instead of `1`.
- Sorting places the object inside its layer's band (`Scene.layerZOrder`), then by its own `zOrder`.
- Hit-testing, the hover text and the say line use the same translation, so a building in Vista is clicked where it is drawn.
- A native for `objectAttachToLayer`, only if ported content needs one.

Related: showing and hiding a whole layer (`roomLayer`) is listed in `design/Room Functions.md`.

### Lighting an object (`objectUseLighting`)

**Priority: low.** One chair, in two scenes, misses the fire's glow.

**What it is.** DeloresDev's `objectUseLighting(actor|object, state)` "sets an object to be lit by room lighting": the scene's ambient tint and its lights, as characters are. Its twin `actorUseLighting(actor|object, state)` is documented the same way and never called. Characters are lit by default and objects aren't, as in TWP, where only objects with `_lit` set (`objectLit`, `objlib.cpp`) are drawn with the lighting shader.

**Where Delores uses it.**

| Scene | Call | When |
|---|---|---|
| AStreet | `objectUseLighting(leatherChair, YES)` (`AStreet.dinky:146`) | every entry |
| Bank | `objectUseLighting(leatherChair, YES)` (`Bank.dinky:38`) | once Lenore works there, and the chair has moved in |

Both are Peter's leather chair, by the burning trash can: lit, it takes the fire's glow, as Peter sitting in it does.

**What we do.** The chair keeps its raw art. Both calls are kept as commented lines in `Delores/Scenes/AStreet.zak` and `Bank.zak`. The rest is already there: `Actor.useLighting` is on for characters and off for objects (`Actor.make`), and `Main` tints only the actors that have it (`Lighting.tintAt`, `design/Lighting.md`).

**What it takes.**

- A native setting `useLighting` directly on the actor in the game, shaped like `Actor.set_visible` and `Actor.set_interactive`, for characters and objects alike (say `Actor.set_lit(object, lit)`, after TWP's `objectLit`).
- Uncommenting the two calls, and checking the chair against the fire's light in both scenes.

### Fast walking (`actorFastWalk`)

**Priority: low.** One walk, the Coroner's, at his usual speed.

**What it is.** DeloresDev's `actorFastWalk(actor, state)` makes an actor walk faster, the same speed-up as the player's double click.

**Where Delores uses it.** The Coroner hurrying out of his office to see the Sheriff (`Coroner.yack:69-75`).

**What we do.** `Yacks/Coroner.yack` walks him at his usual speed. The double-click speed-up exists in the engine (`Actor.setFastWalk`), with no native.

**What it takes.** A native over it, say `Actor.set_fast_walk(actor, fast)`, and the two calls in the Coroner's walk-out.

### Camera bounds (`room_bounds`)

**Priority: low.** Our camera goes up to 10 px further than DeloresDev's, in the Diner and the Vista only.

**What it is.** Every `.wimpy` file has a `room_bounds` rect next to its `room_size`, and DeloresDev's camera stays inside it. The evidence is the Diner: its `room_bounds` is `((10,10),(470,170))`, a 10 px inset on every side of its 480×180 size, and DeloresDev's dev-build Room Info panel shows the Diner's camera center ranging over 170–310. That's exactly the bounds minus half the 320 px view (`design/Lighting.md`, the aside on the camera). TWP has no such field in its data; scripts set bounds with `cameraBounds(xMin, xMax, yMin, yMax)` (`genlib.cpp:135`), and `Camera::clamp` (`camera.cpp:30-40`) clamps to those bounds first, then to the room's size.

**Where Delores uses it.**

| Scene | `room_bounds` | `room_size` |
|---|---|---|
| Diner | `((10,10),(470,170))` | 480×180: 10 px inside every edge |
| Vista | `((0,0),(890,240))` | 900×240: 10 px inside the right edge |
| Nickel | `((1,1),(398,180))` | 400×180 |
| QuickiePal, CoronersOffice, SheriffsOffice, BookStore, Book, Note | start at `(1,1)` | the bounds otherwise match the size |
| Bathroom | `((0,0),(320,240))` | 320×180: 60 px *taller* than the scene; no effect, the view doesn't move |
| the other 11 | equal to `room_size` | |

The `(1,1)` corners look like an editor artifact rather than a design choice; only the Diner, the Vista and the Nickel have a real inset. Inventory's is a string, `"{{10,10},{300,200}}"`, with no `room_size` at all.

**What we do.** `scripts/convert_wimpy.py` drops `room_bounds` (`convert`). `Engine.Camera` clamps its center to the scene's size only (`clampCenter`). So in the Diner and the Vista our camera can go up to 10 px further toward the edge than DeloresDev's.

**What it takes.**

- The converter keeps the rect, as a `bounds` field in the scene JSON, and `Engine.Scene`'s codec reads and writes it (optional, defaulting to the scene's size, so the scene files stay as they are until reconverted).
- `Camera.init` takes the bounds, and `clampCenter` clamps to them minus half the view, then to the scene's size, as TWP's `Camera::clamp` does.
- The Bathroom's bounds are larger than the scene. The converter used to refuse them; it now drops them like any other room's. They have no effect in DeloresDev either: its Bathroom is exactly one screen and the view doesn't move (checked in the game). The camera should still clamp to the scene's size after the bounds, as TWP's `Camera::clamp` does.
- A `cameraBounds`-style native only if ported content needs one; DeloresDev's scripts never call one.
