# Unimplemented

What we know is missing or wrong:

- **Issues** are known bugs: something the engine does wrong today.
- **Unimplemented** is the to-do list: features of DeloresDev (or TWP) the engine doesn't have yet, highest priority first. Each one's priority says why: **high** when ported content can't be finished without it, **medium** when it shows in play, **low** when it barely does.
- **Won't do** are parts of DeloresDev left out on purpose.

Each entry says what DeloresDev (and TWP, when it differs) does, what our engine does instead, and what fixing or implementing it would take.

Once work on an entry starts, its design goes in its own design doc.

## Issues

### At Nickel News

* Walkboxes seems wrong, starting with Delores on the door click on the floor just after the pile of newspapers make her to cut thru them.

### Turning an actor mid-animation

**What it is.** In TWP, turning an actor (`Object::setFacing`, `object.cpp:481-489`) plays its current animation again in the new direction: `play` tries the name as it is, then with the direction's suffix (`_front`, `_back`, `_right`, used flipped for left). If neither exists, nothing new is played, so the actor keeps showing the animation it had (`object.cpp:157-187`). A turn between left and right doesn't even replay: it only flips.

**Where Delores hits it.** Sandy's water (`Yacks/Sandy.yack`, `water`): Delores drinks facing back (`drinking_end` resolves to `drinking_end_back`), then turns right (`Actor.face(Delores, RIGHT)`, DeloresDev's `actorTurnTo(delores, DIR_RIGHT)`). Her costume has no `drinking_end_right`.

**What we do.** `Engine.Actor` keeps only the animation's name and resolves it for the direction the actor is shown in, every frame (`Engine.Animation.resolve`). After the turn, `drinking_end` resolves to nothing, so nothing is drawn: Delores is invisible until something plays another animation, such as her next walk.

**What it takes.** When a turn leaves the current animation with nothing to show in the new direction, the actor keeps showing what it showed before, as TWP does. Either the turn (`Actor.face`, and every other place that changes the shown direction) checks the costume and keeps the old direction for the animation, or the actor remembers the direction its animation was last resolved in and draws with that one when the new direction has none. Tests for a turn to a direction the animation has, and to one it lacks. Sandy's yack stays as DeloresDev wrote it.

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

### An `exit` that waits ends silently

**What it is.** A scene's `exit` and `Game.on_exited_scene` can't wait: the scene they belong to is going away.

**What we do.** `Scene.runExit` runs both as threads of the old scene and stops all of its threads right after, so a wait just ends them there and the rest never runs. Nothing says so. A wait in a plain call is an error ("a waiting call must be a statement on its own"), and `exit` was such a call until `Scene.enter_from` became synchronous (2026-10-21). No ported scene's `exit` waits.

**What it takes.** An error for a waiting `exit`, without new thread API.

### Triggers on the way back from a close-up

**What it is.** Entering a scene puts the selected actor outside its triggers (`Engine.Trigger.reset`), so one she stands in runs its `trigger_enter` on the first frame. That's right when she arrives through a door, but coming back from a close-up isn't an arrival: she never left.

**Where Delores hits it.** The BookStore's `dollTrigger`: reading the assignment while standing by the doll, then leaving the close-up, opens the doll's eyes again.

**What we do.** `Game.showScene` arms the triggers afresh every time, for the close-up and for the way back alike.

**What it takes.** Arming them from where she stands, on the way back only, so a trigger she's in starts out as inside. Undecided. A plain call from inside `Scene.enter_from` would need to give `exit`'s threads their owner and then give the caller's back, which the host can't read, so the threads the calling script starts after `enter_from` would get the wrong owner. Rejected: a new elm-zak `Zak.callAs owner fn args`, too much thread machinery for this.

## Unimplemented

### Specks of dust (`createObject`)

**Priority: high.** The ending needs it.

**What it is.** One speck of dust lies in each scene, for Natalie's `cleaning_up` story ("Story about allergies"). DeloresDev makes it on every scene entry (`createSpeckOfDust`, `Helpers/DustHelpers.dinky:46-75`): the last stage of `_enterRoom`, skipped for close-ups (`SystemHelpers.dinky:383`), and the door exit (`:1157`). A scene with `no_speck_of_dust` never has one: only the Bathroom sets it. The spot is random, in the bottom half of the scene (`random(0, roomSize(room).y/2)`, in DeloresDev's y-up coordinates), clamped into the selected actor's walkbox, and retried up to 10 times until no object is there. The scene keeps it in `_speck_of_dust_pos` for 5 minutes of game time (`_speck_expire_time`), then rolls a new one.

The speck is an object made at runtime (`_create_dust`, `:9-44`): `createObject("Inventory", "speck_of_dust_room")`, drawn at half alpha, with a small hotspot and a low reach. Its first default verb is look at, then pick up. In a dark scene it's called "something" and both verbs say it's too dark. Picking it up hides it, gives Delores the `specksOfDust` item the first time, and counts it (`Inventory.dinky:651-686`): the count sets the item's name and icon (`speck_of_dust_1` to `_10`). Photographing the item for the active `cleaning_up` story needs 10 specks (`SETTING(specks_of_dust_complete)`, `Settings.dinky:58`).

**Where Delores uses it.** Every scene but the Bathroom. It isn't optional: the ending needs all 30 stories turned in (`Natalie.yack:147`, `Note.totalLeftToTurnin() == 0`), `cleaning_up` is one of them, and the session that assigns it can't be turned in without its photo (`Note.isDone()`). It comes up in a later session: the story list is in order of difficulty and `cleaning_up` is about 20th.

**What we do.** `createObject`, as `Scene.create_object(table, sheet, frame)`, `findObjectAt`, as `Scene.actor_at(point)`, and `clampInWalkbox`, as `Actor.closest_reachable_point(actor, point)`. The sprites are in `SpriteSheets/Inventory.json`, `Bathroom.zak` notes `no_speck_of_dust` as unported, and the puzzle chart has it as `DUST` (`design/Puzzle Dependencies.md`).

**What it takes.** The item and the story check are Zak only: an item's name and icon can already be functions (`design/Inventory.md`). The spawn fits `Game.on_entered_scene`, with `Game.time()` for the expiry, `Random.number` and `Scene.size` for the spot and `Actor.in_scene` for the selected actor. `createObject` maps to `Scene.create_object`: like TWP's, the object is gone when its scene is left (after its `exit`), and it isn't saved, so the speck comes back on entry from the position its scene keeps. `findObjectAt` maps to `Scene.actor_at`, and `clampInWalkbox` to `Actor.closest_reachable_point`: where a walk of the actor's there would end, inside the walkboxes connected to its own, which keeps the speck where Delores can reach it. When all 10 tries land on an object, DeloresDev hides a `dust` that doesn't exist there (`DustHelpers.dinky:63-64`): the port only resets `speck_expire_time`, so the next entry tries again. The hotspot, use position, interactive flag and hiding map to `Actor.set_hotspot`, `Actor.set_use_position`, `Actor.set_interactive` and `Actor.hide`. The native that's missing:

| DeloresDev | What it does | What we have |
|---|---|---|
| `objectAlpha(object, alpha)` | the object's opacity | nothing: actors have no alpha |

**Saving** (`design/Save Games.md`). The speck itself needs nothing. An object made at runtime isn't saved, and its verbs are made with it (`_create_dust` writes them there), so after a load the scene's entry makes it again, verbs and all. What it's made from has to survive a load, though, and a save keeps no `_` name and no `_` field but `_key`. So the port drops the `_` from DeloresDev's three:

- `speck_of_dust_pos` and `speck_expire_time`, on the scene. With the `_`, every load would roll each scene a new speck, a way to farm them by reloading. `Game.time()` comes back with a save, so the 5 minutes carry over.
- `first_speck_of_dust`, a public global: a file-local in DeloresDev. With the `_`, the first speck's default verb would be look at again after a load.

The `specksOfDust` item is defined at boot, so a load fills its table in place: its `dust_count` is saved, and `addDust` and its verbs stay the boot's.

DeloresDev's own code has a slip: when all 10 tries land on an object, `createSpeckOfDust` hides `dust` (`DustHelpers.dinky:63`), a local of `_create_dust` that doesn't exist there. The port just makes no speck for that visit.

### The ending (`startEnding`)

**Priority: high.** The game has no ending without it.

**What it is.** DeloresDev's ending cutscene (`Ending.dinky:67-191`), which Natalie starts once every story is turned in (`Natalie.yack:168-176`, `end_game`). Delores feels the glitches in the Nickel, collapses on AStreet, and wakes in the Ending scene, where Ransome walks in from afar, the two talk across fades, then walk away into the distance. Then the credits, which won't be done.

**Where Delores uses it.** Only there. Ransome grows from far away as he walks in, `actorScale(ransome, 0.05)` then `actorScaleTo(ransome, 1.0, 15.0, EASE_IN)`, and fades in, `actorAlpha(ransome, 0.0)` then `actorAlphaTo(ransome, 1.0, 11.0, EASE_IN)`. At the end both shrink to nothing (`actorScaleTo(…, 0.0, 15.0, EASE_OUT)`) and fade out (`actorAlphaTo(…, 0.0, 4.0, EASE_OUT)`).

**What we do.** Nothing: the Ending scene isn't converted (`Ending.wimpy`, `SpriteSheets/Ending.*`), and Natalie's turn-in only exits (`Yacks/Natalie.yack`). Most of the cutscene maps to what we have: `Cutscene.run`, `Scene.show` and `Scene.transition` for `enterRoom` and the overlay fades, `Scene.flash` for `overlayFlashColor` (it takes `#rrggbbaa`), `Actor.set_offset` with a time and curve for `actorOffsetTo`, looping `Actor.play_animation`, `Actor.set_costume`, `Actor.remove`, and `Nickel.stop_typing`. A cutscene already hides the inventory and the options button. Natives that are missing:

| DeloresDev | What it does | What we have |
|---|---|---|
| `actorScale(actor, scale)` | the actor's own scale, times the scene's | nothing: actors are drawn at the scene's scale at their feet (`Actor.renderScale`) |
| `actorScaleTo(actor, scale, time, curve)` | the same, over `time` seconds, along `curve` | nothing; `Actor.set_offset` already slides along the same curves (`Engine.Motor`) |
| `actorAlpha(actor, alpha)` | the actor's opacity | nothing: actors have no alpha (as `objectAlpha`, in the specks of dust above) |
| `actorAlphaTo(actor, alpha, time, curve)` | the same, over `time` seconds, along `curve` | nothing |

Not natives, but missing too:

- **`stopMusic`, `suspendMusic`, `suspendAmbients`:** Zak helpers in DeloresDev's `SoundHelpers.dinky`, not ported yet (`Shared/SoundHelpers.zak`'s header). The suspend flags keep a scene's entry from starting its music pool or ambience again.
- **`setprivatepref` and `syncprefs`:** the ending clears the completed stories and the Bathroom's power, kept between sessions (Settings, below).

Not needed: `cameraAt(Ending.ransomeStartSpot)`. The Ending is 320×180, one screen, and `Scene.show` already parks the camera at its center.

**What it takes.**

- The two pairs of natives, say `Actor.set_scale(actor, scale, time = 0, curve = "linear")` and `Actor.set_alpha(actor, alpha, time = 0, curve = "linear")`, shaped like `Actor.set_offset`, on characters and objects alike. The scale multiplies the scene's, and the alpha reaches the sprite shader, its lighting included.
- The Ending scene, converted with `scripts/convert_wimpy.py`.
- The cutscene in Zak, reachable from a debug scenario, as DeloresDev's `DEBUG(watch_ending)`, until the turn-in leads to it.
- Deciding what follows the walk-off, since the credits won't be done: DeloresDev's last credit line quits the game.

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

Related: showing and hiding a whole layer is `Scene.show_layer`/`hide_layer` (DeloresDev's `roomLayer`).

### Scaling triggers

**Priority: medium.** On MainStreet, Delores is drawn at the wrong size on the Bank's steps, City Hall's steps and in the park.

**What it is.** A scene's `scaling` can be a list of curves instead of one. The first is the scene's own; each of the others names a trigger object, `{ "trigger": "scalingBank", "scaling": [...] }` (TWP's `room.cpp:340-355`). On entering the scene, every trigger object named by a zone becomes a scaling trigger, with no script and no `trigger_enter`/`trigger_leave` (`twp.cpp:1636-1640`). Each frame, while the selected actor's feet are inside one, the scene's curve is that zone's; leaving it switches back to the scene's own (`twp.cpp:2022-2038`). The curve is the scene's, so it most likely scales every actor in the scene, not only the selected one: inferred from TWP's code, not tested (`design/Triggers.md`).

**Where Delores uses it.** Only MainStreet, the only `.wimpy` file in DeloresDev with zones. Its own curve goes from 1.0 at the sidewalk (y 151) to 0.6 at y 130 and above; its walkboxes reach y 121 in all four zones.

| Zone | Its curve | At y 122, against the scene's 0.6 | Why |
|---|---|---|---|
| `scalingBank` | `1.0@151`, `0.8@122` | 0.8 | the steps rise toward the door, not away from the viewer, so she stays near full size |
| `scalingCityHall` | `1.0@151`, `0.7@140`, `0.65@125`, `0.50@122` | 0.5 | the door is further back, so she shrinks more as she climbs |
| `scalingParkLeft`, `scalingParkRight` | `1.0@151`, `0.7@140`, `0.60@130` | 0.6 | she shrinks a little sooner going in: 0.7 at y 140 instead of 0.8 |

**What we do.** `Scene.scalingCodec` reads the zones and keeps them as `Scene.scalingTriggers`, so Scene Studio saves them back unchanged, but the game never reads them. `Main.actorEntities` scales every actor with the scene's own curve (`Scene.scaleAt (Scene.parseScaling scene.scaling)`). On the Bank's steps Delores is drawn at 0.6 instead of about 0.8, 25% too small; at the top of City Hall's, at 0.6 instead of 0.5.

**What it takes.**

- The scene's active curve, picked each frame from where the selected actor's feet are: the zone of the scaling trigger they're inside (the same containment test as `Actor.crossTriggers`, against the trigger object's hotspot), else the scene's own. It isn't stored, so nothing has to be reset on a scene change.
- `Main.actorEntities`, the only reader of the scale today, using that curve instead of `scene.scaling`.
- Parsing each zone's curve once, as `parseScaling` does for the scene's own.
- Checking it live on MainStreet's steps against the table above, and whether DeloresDev scales the other actors in the scene with the zone's curve too.

### Settings (`getSetting`, `setuserpref`)

**Priority: medium.** The first opening can be skipped, the volumes and the text speed are lost on reload, and the debug starts are edited by hand in `Boot.zak`.

**What it is.** DeloresDev reads its settings at boot (`Settings.dinky`), from user preferences that outlive the game, and writes some back with `setuserpref`:
- **For the player:** `seen_opening`, set at the end of the opening (`StartScreen.dinky:29`): until then, the opening can't be skipped (`StartScreen.dinky:11-13`). Also `hoverPop`, `smallFont`, `language` and fullscreen, and the volumes and the text speed (`sayLineSpeed`) from the options screen.
- **For testing (`DEBUG(...)`):** `skipIntro` (start in the Nickel, with the camera, skipping the opening and the start screen), `scenario`, `startRoom` and `startPos` (Ctrl-J saves where Delores stands), `force_story`, `unlimited_photos`, `retake_photos`, and more.

**What we do.**
- Nothing is stored between sessions. The options dialog (`Engine.Ui.Options`) changes the volumes and the text speed for this session only.
- The opening is always skippable, as if it had been seen, until Delores walks into the Nickel.
- The opening can't be skipped from boot: no `SKIP_OPENING`, as DeloresDev's `skipIntro`. `DEBUG_SCENARIO` and `FORCE_STORY` are consts in `Boot.zak`, changed by hand.

**What it takes.** A settings store in `localStorage`, through a port pair, as the saved game is (`design/Save Games.md`), read at boot and written when one changes. Scripts reach it through natives, say `Game.setting(name, default)` and `Game.set_setting(name, value)`. The options dialog stores the volumes and the text speed there too. The debug settings could be set from the browser console, or a debug panel.

### Lighting an object (`objectUseLighting`)

**Priority: low.** One chair, in two scenes, misses the fire's glow.

**What it is.** DeloresDev's `objectUseLighting(actor|object, state)` "sets an object to be lit by room lighting": the scene's ambient tint and its lights, as characters are. Its twin `actorUseLighting(actor|object, state)` is documented the same way and never called. Characters are lit by default and objects aren't, as in TWP, where only objects with `_lit` set (`objectLit`, `objlib.cpp`) are drawn with the lighting shader.

**Where Delores uses it.**

| Scene | Call | When |
|---|---|---|
| AStreet | `objectUseLighting(leatherChair, YES)` (`AStreet.dinky:146`) | every entry |
| Bank | `objectUseLighting(leatherChair, YES)` (`Bank.dinky:38`) | once Lenore works there, and the chair has moved in |

Both are Peter's leather chair, by the burning trash can: lit, it takes the fire's glow, as Peter sitting in it does.

**What we do.** The chair keeps its raw art. Both calls are kept as commented lines in `Delores/Scenes/AStreet.zak` and `Bank.zak`. The rest is already there: `Actor.useLighting` is on for characters and off for objects (`Actor.character`, `Actor.object`), and `Main` tints only the actors that have it (`Lighting.tintAt`, `design/Lighting.md`).

**What it takes.**

- A native setting `useLighting` directly on the actor in the game, shaped like `Actor.set_visible` and `Actor.set_interactive`, for characters and objects alike (say `Actor.set_lit(object, lit)`, after TWP's `objectLit`).
- Uncommenting the two calls, and checking the chair against the fire's light in both scenes.

### Fast walking (`actorFastWalk`)

**Priority: low.** One walk, the Coroner's, at his usual speed.

**What it is.** DeloresDev's `actorFastWalk(actor, state)` makes an actor walk faster, the same speed-up as the player's double click.

**Where Delores uses it.** The Coroner hurrying out of his office to see the Sheriff (`Coroner.yack:69-75`).

**What we do.** `Yacks/Coroner.yack` walks him at his usual speed. The double-click speed-up exists in the engine (`Actor.setFastWalking`), with no native.

**What it takes.** A native over it, say `Actor.set_fast_walk(actor, fast)`, and the two calls in the Coroner's walk-out.

### Camera zoom (`cameraZoomFromTo`)

**Priority: low.** The opening cuts to AStreet at its usual size, where DeloresDev pulls back from Delores.

**What it is.** DeloresDev's `cameraZoomFromTo(time, from, to)` zooms the camera from one scale to another over `time` seconds.

**Where Delores uses it.** Once: the opening's first line in AStreet, `cameraZoomFromTo(20.0, 1.0, 1.5)` (`Natalie.yack:15-16`). Morena's yack has four more, all commented out.

**What we do.** `Natalie.yack`'s `start_assignment` leaves it out: AStreet shows at once.

**What it takes.** A zoom on the camera (`Engine.Camera`), drawn at the scene's `pixelScale` times the zoom, with the click hit-testing (`Main.toScenePoint`) scaled to match, and a native over it, say `Camera.zoom(from, to, time)`.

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

### Eyes toward the speaker in a conversation (`actorEyesLook`)

**Priority: low.** In a conversation, the one being talked to doesn't turn its eyes toward whoever started it.

**What it is.** When a conversation starts, DeloresDev's `_startYack` (`YackHelpers.dinky:127-169`) turns the second actor toward the first, unless it has `no_yack_face`, then turns its eyes toward it too: `actorEyesLook(yack_actor2, yack_actor1)` (`:156`). Given an actor instead of a direction, `actorEyesLook` (`IdleHelpers.dinky:26-51`) compares the two x positions: within 10 px it looks front, otherwise right or left, by showing the `eyes_right` or `eyes_left` layer. An actor with its own `beginYack` (only Dave, who looks front) replaces both.

**What we do.** `Game.on_yack_started` (`Shared/YackHelpers.zak`) turns the two to face each other, but leaves their eyes as they are. `actor_eyes_look(actor, direction)` (`Shared/IdleHelpers.zak`) only takes `LEFT`, `RIGHT` or `FRONT`, since the idles are its only callers.

**What it takes.**

- `actor_eyes_look` also taking an actor or object to look toward, by the same 10 px rule.
- `Game.on_yack_started` calling it for the second actor, in the current scene, as `_startYack` does.
- Dave's `beginYack`/`endYack`, which turn his eyes front, if his eyes ever end up elsewhere when a conversation starts or ends.

### Pausing behind the options dialog (`openOptions`)

**Priority: low.** The game goes on behind the options dialog: a cutscene or a conversation runs on while the player sets the volumes.

**What it is.** DeloresDev's `openOptions` (`Options.dinky:240-254`) freezes the game (`freezeGame(YES)`), pauses the music, the effects and the voices (`pauseAllSounds`), and plays `pause_music` in a group of its own, `paused`, at the music's volume. `closeOptions` (`:223-238`) stops the pause music and resumes the rest. DeloresDev's pause key, space, pauses the same way (`_pauseGame`, `SystemHelpers.dinky:1211-1232`), and also shows "Game Paused" across the screen.

**What we do.** Opening the dialog only shows it: the frame update (`Main`'s `AnimationFrame`) goes on, and so do the threads, the actors, the conversation and the sounds. The track is already there, `music/pause_music.mp3` (`Sounds.pause_music`, `Delores/Sounds.zak`). There's no pause key.

**What it takes.**

- `Main` skipping the frame update while `optionsOpen`.
- The time the dialog was open taken out of the clock: animations and sounds are timed by the real clock (`lastFrameTime`, each sound's start time), so after closing they'd jump ahead by it. Either shifting their times by it, or a game clock that stops.
- Pausing the sounds that play, and resuming each where it stopped.
- The pause music, named in the game's settings (`Settings.toml`'s `[options]`, as the options button's art is), played at the music's volume while the dialog is open.

### The buttons' alpha and wiggle (`imageAlpha`, `imageWiggle`)

**Priority: low.** At rest, the options button is fully opaque, where DeloresDev's is half see-through.

**What it is.** DeloresDev's options gear is drawn at half alpha, and fully opaque under the mouse (`imageAlpha`, 0.5 and 1). Both buttons wiggle on hover with `imageWiggle(image, 0.25, 2, n)`, where `n` is 1 for the close-up's exit button and 2 for the gear; what `n` does is unknown.

**What we do.** `Engine.Ui.Button` draws the gear always opaque, and wiggles both buttons the same way, with no `n`.

**What it takes.** The rest and hover alpha as button settings (the `[options]` table in `Settings.toml`), and finding out what `n` does, from DeloresDev's docs or a recording of the gear.

## Won't do

### The start screen (`StartScreen`)

**What it is.** DeloresDev boots into the StartScreen scene (`Boot.dinky:197`, `StartScreen.dinky:59-115`): its music, a reference card of the controls, and a blinking "click to continue". A click or Esc starts the opening.

**Why not.** It's a title screen in front of the game, and it would need scene-level click and key handlers in the engine for that one screen. The game starts with the opening instead (`Boot.zak`'s `start_opening`). The scene's files aren't copied into `Delores/`.

### The credits (`rollCredits`)

**What it is.** After the ending cutscene, DeloresDev scrolls the 403 lines of `Data/Credits.txt` up the Ending scene (`rollCredits`, `Ending.dinky:11-64`): one line a second, each one a Savior1 text image that rises for 20 s and fades in and out, some scaled up or down, a few playing a sound or showing the FMOD logo. The last line quits the game.

**Why not.** The credits don't matter in the game, and they'd need text drawing, image tweens and the credits file for nothing else.

### Sprite glyphs in fonts (`fontAddImage`)

**What it is.** DeloresDev can draw a character of a font with a sprite: `fontAddImage(NOTE_FONT, "✓", UI_SHEET+":text_checkmark_big", …)` (`Boot.dinky:122-123`), so the assignment sheet's check mark is drawn art, not a glyph.

**Why not.** It's a workaround for a font that lacks a glyph. A game should pick fonts that have the characters its texts use. `Scene.draw_text` draws only fonts, so a missing glyph comes from the browser's fallback font. Our Savior1 has the assignment sheet's check mark as a `✓` glyph instead, traced from the sprite (`scripts/add_checkmark_glyph.py`).
