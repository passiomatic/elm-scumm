# Unimplemented

What we know is missing or wrong, and have deliberately left for later:

- **Issues** are known bugs: something the engine does wrong today.
- **Unimplemented** lists features of DeloresDev (or TWP) we have chosen to leave for after version 1.

Each entry says what DeloresDev (and TWP, when it differs) does, what our engine does instead, and what fixing or implementing it would take.

Work that is still being designed or built belongs in its own design doc; this list is only for what is parked.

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

**What it is.** A code block in a `.yack` file runs as a thread, and the conversation waits for it to end (`design/Yack.md`, "Phase 4: as built").

**What we do.** An error before the block's first wait ends the conversation, naming the yack and its line. An error after a wait is dropped by `Zak.tick`, and `Main.tickZak` logs it with the `.yack` line but not the file name: a thread's error carries no file. The conversation then carries on as if the block had ended, since `Zak.isThreadRunning` can't tell a failure from an end.

**What it takes.** `Zak` saying which thread failed, so the runner can name the yack and end the conversation, as it does for an error before the first wait.

### `Thread.join` can resolve a frame late

**What it is.** `Thread.join` suspends a thread until another one ends.

**What we do.** `Zak.tick` resumes threads in one pass, in the order they were created. A joining thread created before the thread it joins is checked before that thread ends in the same pass, so it resumes one frame later than it could. It never stalls. elm-zak documents it in `Zak.Internal.Interpreter`'s `tick`.

**What it takes.** Resolving the time-based waits first, then checking every join against the threads that are left, until nothing changes within the tick. Nothing ported depends on it: DeloresDev's own `threadrunning` is only ever a check inside an `if`, never a wait.

## Unimplemented

### Objects on parallax layers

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

### Camera bounds (`room_bounds`)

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

### Lighting an object (`objectUseLighting`)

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
