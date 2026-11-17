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

### An `exit` that waits ends silently

**What it is.** A scene's `exit` and `Game.on_exited_scene` can't wait: the scene they belong to is going away.

**What we do.** `Scene.runExit` runs both as threads of the old scene and stops all of its threads right after, so a wait just ends them there and the rest never runs. Nothing says so. A wait in a plain call is an error ("a waiting call must be a statement on its own"), and `exit` was such a call until `Scene.enter_from` became synchronous (2026-10-21). No ported scene's `exit` waits.

**What it takes.** An error for a waiting `exit`, without new thread API.

### Triggers on the way back from a close-up

**What it is.** Entering a scene puts the selected actor outside its triggers (`Engine.Trigger.reset`), so one she stands in runs its `trigger_enter` on the first frame. That's right when she arrives through a door, but coming back from a close-up isn't an arrival: she never left.

**Where Delores hits it.** The BookStore's `dollTrigger`: reading the assignment while standing by the doll, then leaving the close-up, opens the doll's eyes again.

**What we do.** `Game.showScene` arms the triggers afresh every time, for the close-up and for the way back alike.

**What it takes.** Arming them from where she stands, on the way back only, so a trigger she's in starts out as inside. Undecided. A plain call from inside `Scene.enter_from` would need to give `exit`'s threads their owner and then give the caller's back, which the host can't read, so the threads the calling script starts after `enter_from` would get the wrong owner. Rejected: a new elm-zak `Zak.callAs owner fn args`, too much thread machinery for this.

### A layered animation's own `fps`

**Priority: low.** Eight animations may play at the wrong speed, if DeloresDev reads the value at all.

**What it is.** A costume animation made of layers can carry an `fps` of its own, next to its `layers`, besides each layer's. TWP ignores it: `Anim::setAnim` (`engines/twp/scenegraph.cpp:336-357`) gives each layer its own `fps`, or the play call's, never its parent animation's. Whether DeloresDev does the same is unknown; its engine source isn't public.

**Where Delores hits it.** Nine animations have an `fps` on the animation and none on any layer, so they play at 10. For eight of them that's a different speed:

- slower than their own `fps` of 12: Delores's `drinking_start_back`, `drinking_loop_back`, `drinking_end_back` and `shift_bag_front`;
- faster than their own: Delores's `shift_weight_front` (5) and `kick_back` (6), and Natalie's `typing_front` and `typing_return_front` (8).

Delores's `full_cry_front` asks for 10, so it's right either way.

**What we do.** As TWP does: a layer plays at its own `fps`, or 10 without one (`Engine.Animation.stepAt`, `defaultFps`). The animation's `fps` counts only for a plain list of frames. The guide says so ([Costumes](../guide/Actor.md#costumes)).

**What it takes.** First, checking DeloresDev: play one of those animations side by side with ours and compare their speed. If DeloresDev uses the animation's `fps`, a layer without its own takes the animation's (in `stepAt`, and in `playDurationMs`), with a test, and the guide's Costumes section changes to match.

## Unimplemented

### The ending (`startEnding`)

**Priority: high.** The game has no ending without it.

**What it is.** DeloresDev's ending cutscene (`Ending.dinky:67-191`), which Natalie starts once every story is turned in (`Natalie.yack:168-176`, `end_game`). Delores feels the glitches in the Nickel, collapses on AStreet, and wakes in the Ending scene, where Ransome walks in from afar, the two talk across fades, then walk away into the distance. Then the credits, which won't be done.

**Where Delores uses it.** Only there. Ransome grows from far away as he walks in, `actorScale(ransome, 0.05)` then `actorScaleTo(ransome, 1.0, 15.0, EASE_IN)`, and fades in, `actorAlpha(ransome, 0.0)` then `actorAlphaTo(ransome, 1.0, 11.0, EASE_IN)`. At the end both shrink to nothing (`actorScaleTo(…, 0.0, 15.0, EASE_OUT)`) and fade out (`actorAlphaTo(…, 0.0, 4.0, EASE_OUT)`).

**What we do.** Nothing: the Ending scene isn't converted (`Ending.wimpy`, `SpriteSheets/Ending.*`), and Natalie's turn-in only exits (`Yacks/Natalie.yack`). Most of the cutscene maps to what we have: `Cutscene.run`, `Scene.show` for `enterRoom`, `Scene.fade_out` and `Scene.fade_in` for the overlay fades, `Scene.flash` for `overlayFlashColor` (it takes `#rrggbbaa`), `Actor.set_offset` with a time and curve for `actorOffsetTo`, looping `Actor.play_animation`, `Actor.set_costume`, `Actor.remove`, and `Nickel.stop_typing`. A cutscene already hides the inventory and the options button. Natives that are missing:

| DeloresDev | What it does | What we have |
|---|---|---|
| `actorScale(actor, scale)` | the actor's own scale, times the scene's | nothing: actors are drawn at the scene's scale at their feet (`Actor.renderScale`) |
| `actorScaleTo(actor, scale, time, curve)` | the same, over `time` seconds, along `curve` | nothing; `Actor.set_offset` already slides along the same curves (`Engine.Motor`) |
| `actorAlpha(actor, alpha)` | the actor's opacity | nothing: actors have no alpha (as `objectAlpha`, for the speck of dust below) |
| `actorAlphaTo(actor, alpha, time, curve)` | the same, over `time` seconds, along `curve` | nothing |

Not natives, but missing too:

- **`stopMusic`, `suspendMusic`, `suspendAmbients`:** Zak helpers in DeloresDev's `SoundHelpers.dinky`, not ported yet (`shared/SoundHelpers.zak`'s header). The suspend flags keep a scene's entry from starting its music pool or ambience again.
- **`setprivatepref` and `syncprefs`:** the ending clears the completed stories and the Bathroom's power, which DeloresDev keeps between sessions. Ours are in the saved game (`Note.zak`, `design/Stories.md`), so the ending resets the globals instead.

Not needed: `cameraAt(Ending.ransomeStartSpot)`. The Ending is 320×180, one screen, and `Scene.show` already parks the camera at its center.

**What it takes.**

- The two pairs of natives, say `Actor.set_scale(actor, scale, time = 0, curve = "linear")` and `Actor.set_alpha(actor, alpha, time = 0, curve = "linear")`, shaped like `Actor.set_offset`, on characters and objects alike. The scale multiplies the scene's, and the alpha reaches the sprite shader, its lighting included.
- The Ending scene, converted with `scripts/convert_wimpy.py`.
- The cutscene in Zak, reachable from a debug scenario, as DeloresDev's `DEBUG(watch_ending)`, until the turn-in leads to it.
- Deciding what follows the walk-off, since the credits won't be done: DeloresDev's last credit line quits the game.

### Scaling triggers

**Priority: medium.** On MainStreet, Delores is drawn at the wrong size on the Bank's steps, City Hall's steps and in the park.

**What it is.** A scene's `scaling` can be a list of curves instead of one. The first is the scene's own; each of the others names a trigger object, `{ "trigger": "scalingBank", "scaling": [...] }` (TWP's `room.cpp:340-355`). On entering the scene, every trigger object named by a zone becomes a scaling trigger, with no script and no `trigger_enter`/`trigger_leave` (`twp.cpp:1636-1640`). Each frame, while the selected actor's feet are inside one, the scene's curve is that zone's; leaving it switches back to the scene's own (`twp.cpp:2022-2038`). The curve is the scene's, so it most likely scales every actor in the scene, not only the selected one: inferred from TWP's code, not tested.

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

### Remembering the opening, and debug starts (`getSetting`, `setuserpref`)

**Priority: medium.** The first opening can be skipped, and the debug starts are edited by hand in `Boot.zak`.

**What it is.** DeloresDev reads its settings at boot (`Settings.dinky`), from user preferences that outlive the game, and writes some back with `setuserpref`:
- **For the player:** `seen_opening`, set at the end of the opening (`StartScreen.dinky:29`): until then, the opening can't be skipped (`StartScreen.dinky:11-13`). Also `hoverBeep`, `hoverPop`, `smallFont`, `language` and fullscreen, from its options screen.
- **For testing (`DEBUG(...)`, read only in a debug build, `getDebugSetting`):** `skipIntro` (start in the Nickel, with the camera, skipping the opening and the start screen), `debugScenario`, `startRoom` and `startPos` (Ctrl-J saves where Delores stands), `forceStory`, `debugUnlimitedPhotos`, `debugRetakePhotos`, and more.

**What we do.**
- The player's options the dialog has, the two volumes and the text speed, are kept between sessions (`Engine.Options`, stored by `game.html` as `scumm:options:<game>` when the dialog closes). Nothing else is.
- The opening is always skippable, as if it had been seen, until Delores walks into the Nickel.
- `DEBUG_SCENARIO` and `FORCE_STORY` are consts in `Boot.zak`, changed by hand. `skipIntro` is the "Nickel w/Camera" scenario.

**What it takes.** More stored options, and natives for scripts to read and write them, say `Game.option(name, default)` and `Game.set_option(name, value)`, for `seen_opening`. The debug starts could come from the address in a debug build (`?scenario=...`), as `?new` does, instead of being stored.

### Lighting an object (`objectUseLighting`)

**Priority: low.** One chair, in two scenes, misses the fire's glow.

**What it is.** DeloresDev's `objectUseLighting(actor|object, state)` "sets an object to be lit by room lighting": the scene's ambient tint and its lights, as characters are. Its twin `actorUseLighting(actor|object, state)` is documented the same way and never called. Characters are lit by default and objects aren't, as in TWP, where only objects with `_lit` set (`objectLit`, `objlib.cpp`) are drawn with the lighting shader.

**Where Delores uses it.**

| Scene | Call | When |
|---|---|---|
| AStreet | `objectUseLighting(leatherChair, YES)` (`AStreet.dinky:146`) | every entry |
| Bank | `objectUseLighting(leatherChair, YES)` (`Bank.dinky:38`) | once Lenore works there, and the chair has moved in |

Both are Peter's leather chair, by the burning trash can: lit, it takes the fire's glow, as Peter sitting in it does.

**What we do.** The chair keeps its raw art. Both calls are kept as commented lines in `delores/Scenes/AStreet.zak` and `Bank.zak`. The rest is already there: `Actor.useLighting` is on for characters and off for objects (`Actor.character`, `Actor.object`), and `Main` tints only the actors that have it (`Lighting.tintAt`, `design/Lighting.md`).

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

**What we do.** `Game.on_yack_started` (`shared/YackHelpers.zak`) turns the two to face each other, but leaves their eyes as they are. `actor_eyes_look(actor, direction)` (`shared/IdleHelpers.zak`) only takes `LEFT`, `RIGHT` or `FRONT`, since the idles are its only callers.

**What it takes.**

- `actor_eyes_look` also taking an actor or object to look toward, by the same 10 px rule.
- `Game.on_yack_started` calling it for the second actor, in the current scene, as `_startYack` does.
- Dave's `beginYack`/`endYack`, which turn his eyes front, if his eyes ever end up elsewhere when a conversation starts or ends.

### Pausing behind the options dialog (`openOptions`)

**Priority: low.** The game goes on behind the options dialog: a cutscene or a conversation runs on while the player sets the volumes.

**What it is.** DeloresDev's `openOptions` (`Options.dinky:240-254`) freezes the game (`freezeGame(YES)`), pauses the music, the effects and the voices (`pauseAllSounds`), and plays `pause_music` in a group of its own, `paused`, at the music's volume. `closeOptions` (`:223-238`) stops the pause music and resumes the rest. DeloresDev's pause key, space, pauses the same way (`_pauseGame`, `SystemHelpers.dinky:1211-1232`), and also shows "Game Paused" across the screen.

**What we do.** Opening the dialog only shows it: the frame update (`Main`'s `AnimationFrame`) goes on, and so do the threads, the actors, the conversation and the sounds. The track is already there, `music/pause_music.mp3` (`Sounds.pause_music`, `delores/Sounds.zak`). There's no pause key.

**What it takes.**

- `Main` skipping the frame update while `optionsOpen`.
- The time the dialog was open taken out of the clock: animations and sounds are timed by the real clock (`lastFrameTime`, each sound's start time), so after closing they'd jump ahead by it. Either shifting their times by it, or a game clock that stops.
- Pausing the sounds that play, and resuming each where it stopped.
- The pause music, named in the game's settings (an `[options]` table in `Settings.toml`), played at the music's volume while the dialog is open.

### The speck of dust's look (`objectAlpha`, `objectUsePos`)

**Priority: low.** Only the speck's look and Delores's stance at it.

**What it is.** DeloresDev draws the speck at half alpha (`objectAlpha(dust, 0.5)`, `DustHelpers.dinky:16`) and gives it a use position 4 px behind it, facing front (`objectUsePos(dust, point(0,4), DIR_FRONT)`, `:15`).

**What we do.** The speck (`delores/Dust.zak`) is drawn opaque, and Delores picks it up standing on it, facing right: the default use position of an object made at runtime.

**What it takes.** An alpha on actors, in the drawing too, which the ending's `actorAlpha` needs as well (above). For the use position, a native that sets one from an offset and a facing, relative to the object, as `objectUsePos` does: `Actor.set_use_position` only copies one from a spot, an object or an actor. BookStore's book (`BookStore.dinky:91`) uses `objectUsePos` that way too.

### The buttons' alpha and wiggle (`imageAlpha`, `imageWiggle`)

**Priority: low.** At rest, the options button is fully opaque, where DeloresDev's is half see-through.

**What it is.** DeloresDev's options gear is drawn at half alpha, and fully opaque under the mouse (`imageAlpha`, 0.5 and 1). Both buttons wiggle on hover with `imageWiggle(image, 0.25, 2, n)`, where `n` is 1 for the close-up's exit button and 2 for the gear; what `n` does is unknown.

**What we do.** `Engine.Ui.Button` draws the gear always opaque, and wiggles both buttons the same way, with no `n`.

**What it takes.** The rest and hover alpha as button settings (`options_button_alpha` and `options_button_hover_alpha` in `Settings.toml`'s `[ui]`), and finding out what `n` does, from DeloresDev's docs or a recording of the gear.

### Holding the button to walk (`hold_to_move`)

**Priority: low.** Every walk takes a click: holding the button down doesn't steer.

**What it is.** In DeloresDev, a press on the floor, or a double click's second press, turns on `hold_to_move` (`_clickedDownAt`, `SystemHelpers.dinky:982-1006`). While the button is down, `_clickedDragAt` (`:1033-1045`) cancels the sentence and walks the selected actor to the mouse every 0.25 s, if it's more than 5 px away, and keeps a fast walk fast. There's no hover text meanwhile (`:919`). Letting go ends it (`_clickedUpAt`).

**What we do.** A press on the floor starts one walk, to that point. The double click's fast walk is there (`Actor.setFastWalking`).

**What it takes.** In `Main`: a flag that a press on the floor sets and the release clears, and while it's set, a new walk to the mouse at most every 0.25 s and no hover text.

### Checking a verb again on arrival (`okverb_*` in `_callVerb`)

**Priority: low.** It only shows when something changes during the walk.

**What it is.** DeloresDev's `_callVerb` (`SystemHelpers.dinky:796-815`) checks the verb's `okverb_*` again when the actor arrives, and runs nothing if it no longer passes: a door opened by someone else during the walk isn't opened twice.

**What we do.** `default_verb` and the pop-up check `can_*` at the click. `_call_verb` (`shared/SystemHelpers.zak`) checks it again only for a two-object verb.

**What it takes.** `_call_verb` calling `can(object, verb, nil)` for a one-object verb too, and running nothing when it says no.

### Translations (`TEXT`, `TR`)

**Priority: low.** The game is in English only.

**What it is.** DeloresDev's texts are `TEXT(id, "fallback")` and `SAY(id, "fallback")`, looked up when shown by `TR` (`TranslationHelpers.dinky:122-144`) in `Data/Translations_<lang>.tsv`. A leading `^` means "don't translate".

**What we do.** Plain English strings, in the scripts, the yacks and `master_verb_names` (`delores/Verbs.zak`).

**What it takes.** Loading a translation table, a lookup wherever text is shown (say lines, hover text, pop-up rows, scene texts, yack choices), and string ids in the content.

## Won't do

### The verb hooks no content needs (`min_use_dist`, `cantReach`, `preverb_*`)

**What it is.** In DeloresDev, an actor can set its own `min_use_dist` and `min_talk_dist` and its own `cantReach()` reply (`ActorHelpers.dinky:57-63`). A verb can have a `preverb_*` that runs first and can cancel it (`Defines.dinky:39`, `_callVerb`).

**Why not.** No DeloresDev actor changes the distances or the reply, so `shared/SystemHelpers.zak` has only `MIN_USE_DIST`, `MIN_TALK_DIST` and "I can't reach that.". The four preverbs (the camera, the Nickel's door, the Bathroom's two faucets) are ported into their verbs.

### The trigger options no content uses (`any_actor`, `trigger_on`, `removeTrigger`)

**What it is.** DeloresDev's `_triggerCallback` (`SystemHelpers.dinky:1093-1127`) can run a trigger for any actor (`any_actor`), arm only its enter or its leave (`trigger_on`, with `TRIGGER_ENTER` and `TRIGGER_LEAVE`), call a combined `trigger(actor, state)` handler, or the code passed to `addTrigger`. `removeTrigger` takes one away.

**Why not.** No room uses them: they appear only in `SystemHelpers.dinky`. Triggers here are armed on entering the scene, run `trigger_enter` or `trigger_leave` for the selected actor, and are switched with `Scene.enable_trigger` and `Scene.disable_trigger`. A trigger that fires once (`once`) disables itself. The sliding doors' `trigger(actor, state)` is ported as `door_trigger` (`shared/DoorHelpers.zak`).

### What a cutscene doesn't do (`threadpauseglobal`, `cameraFollow`, `endYack`)

**What it is.** DeloresDev's cutscene pauses the global threads while it runs (`_startCutscene`, `CutsceneHelpers.dinky:23-29`), and when it ends the camera follows the selected actor (`_endCutscene`, `:40-47`). A cutscene started during a conversation ends the conversation (`cutscenes.html`).

**Why not.** Threads here belong to an owner and stop with it, instead of being global or local. DeloresDev's only global threads are the opening, the credits and the inventory's slide, and its idle loops already check `inCutscene()`, as ours check `Game.is_input_off()`. No cutscene body moves the camera off Delores: the Ending's `cameraAt` is a no-op on its one-screen scene. And no script starts a cutscene during a conversation, so `Cutscene.run` treats it as an error, as it does a cutscene inside another.

### DeloresDev's verb bugs

**What it is.** Things in DeloresDev's verb code that look like mistakes:

- `door_trigger` is hard-coded to `quickiePalDoor.verb_open()`/`verb_close()` (`SystemHelpers.dinky:141, 144`), whatever door it's attached to.
- `if ("min_use_dist" !in actor) min_use_dist <- MIN_USE_DIST` has no `actor.` prefix (`ActorHelpers.dinky:57-58`).
- The distance check for `noun2` in `_actorArrived` ignores `verb_not_close` (`SystemHelpers.dinky:661-664`).
- A left click on an inventory item skips the `okverb` check (`UIHelpers.dinky:159-162`) that a scene click makes (`SystemHelpers.dinky:997`).
- The empty `verb_instant` label is truthy, so its hover text starts with a space (`SystemHelpers.dinky:849`).
- The drawer's close sound checks `this.sound` but plays `this.door_sound.close` (`SystemHelpers.dinky:312-313`).

**Why not.** None of them is behavior the game relies on.

### Once per conversation (`[temponce]`)

**What it is.** A yack choice marked `[temponce]` is spent when the menu shows it, whether or not it's picked, and comes back in the next conversation (`design/Yack.md`, section 4). DeloresDev uses it twice, both on Natalie's main menu.

**Why not.** A third kind of once marker, with state of its own in the running conversation, for two choices that don't need it. "Want to see my work so far?" already hides itself once it's picked (`natalie_seen_work`), and "How long will this assignment last?" does no harm asked twice. Both keep their other conditions. A leftover `[temponce]` is now an ordinary Zak condition, an undefined name.

### The interface sounds (`hover_beep`, `openInventory`, `closeInventory`)

**What it is.** DeloresDev beeps when the hover text moves to a new object, a dragged item's target included (`hoverObject`, `SystemHelpers.dinky:931`, `UIHelpers.dinky:259`), and when the verb pop-up opens (`openVerbMenu`, `VerbHelpers.dinky:373`), unless the player turns `hover_beep` off (`Settings.dinky:68`). Its inventory plays a sound sliding open and shut (`UIHelpers.dinky:40, 103`).

**Why not.** The beeps are barely audible in DeloresDev too: their files peak at −26 and −23 dB. Playing them meant the engine naming a game's sound files, and a game without them logging a warning on every hover. The inventory row here is always on screen, so its slide sounds have nothing to go with. The files aren't converted (`scripts/convert_sounds.py`'s `SKIPPED_FOLDERS`).

### The start screen (`StartScreen`)

**What it is.** DeloresDev boots into the StartScreen scene (`Boot.dinky:197`, `StartScreen.dinky:59-115`): its music, a reference card of the controls, and a blinking "click to continue". A click or Esc starts the opening.

**Why not.** It's a title screen in front of the game, and it would need scene-level click and key handlers in the engine for that one screen. The game starts with the opening instead (`Boot.zak`'s `start_opening`). The scene's files aren't copied into `delores/`.

### The credits (`rollCredits`)

**What it is.** After the ending cutscene, DeloresDev scrolls the 403 lines of `Data/Credits.txt` up the Ending scene (`rollCredits`, `Ending.dinky:11-64`): one line a second, each one a Savior1 text image that rises for 20 s and fades in and out, some scaled up or down, a few playing a sound or showing the FMOD logo. The last line quits the game.

**Why not.** The credits don't matter in the game, and they'd need text drawing, image tweens and the credits file for nothing else.

### Sprite glyphs in fonts (`fontAddImage`)

**What it is.** DeloresDev can draw a character of a font with a sprite: `fontAddImage(NOTE_FONT, "✓", UI_SHEET+":text_checkmark_big", …)` (`Boot.dinky:122-123`), so the assignment sheet's check mark is drawn art, not a glyph.

**Why not.** It's a workaround for a font that lacks a glyph. A game should pick fonts that have the characters its texts use. `Scene.draw_text` draws only fonts, so a missing glyph comes from the browser's fallback font. Our Savior1 has the assignment sheet's check mark as a `✓` glyph instead, traced from the sprite (`scripts/add_checkmark_glyph.py`).
