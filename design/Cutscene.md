# Threads, Cutscenes and Input

How script threads, cutscenes and blocking input should work in this engine. The first part is the proposed model, **ownership**. The second part is the background it came from: how DeloresDev and TWP handle the same things, and what this engine does today. It's a working design log, like the other `design/` docs. All six phases are implemented; phase 4, cutscenes, came last, after a change to the thread model (see "Proposed order of work").

**Sources:**
- DeloresDev, local checkout `~/Projects/DeloresDev`:
  - docs: `HelpDocsHtml/debug_functions.html` (thread API), `threads.html` (`breakwhile*`), `cutscenes.html`, `gamesystem_callbacks.html` (`inputOff`), `defines.html` (input states), `dinky_variables.html`;
  - scripts: `Scripts/Helpers/SystemHelpers.dinky`, `Scripts/Helpers/CutsceneHelpers.dinky`, `Scripts/Defines.dinky`, `Scripts/Rooms/*.dinky`.

  DeloresDev's engine source isn't public. Most of the HTML docs are one line of markup, so they're cited by file and entry, not line.
- TWP (`engines/twp` in ScummVM, master as of 2026-10-06), fetched with `gh`: `thread.{h,cpp}`, `syslib.cpp`, `twp.{h,cpp}`, `squtil.cpp`, `resmanager.{h,cpp}`, `task.h`, `savegame.cpp`, `genlib.cpp`.
- This engine: `../elm-zak/src/Zak/Internal/{Interpreter,Runtime}.elm`, `../elm-zak/src/Zak/Internal/Library/Thread.elm`, `src/Engine/Scene.elm`, `src/Main.elm`, `Delores/*.zak`.

Points marked *(inferred)* are readings of the code or scripts, not something stated in them.

## Proposed model: every thread has an owner

**In one sentence:** every running script belongs to something, and dies with it.

### Why not copy DeloresDev and TWP

Their model (see "Background" below) works, but each rule patches the one before:
- **Every thread is "local" or "global",** decided when it starts. Local threads die on a room change, except the thread that *caused* the change, which has to be spared or `exitRoomFromDoor` breaks.
- **When they die is subtle:** after the old room's `exit()`, before the new room's `enter()`.
- **Cutscenes pause global threads but not local ones,** and there's a per-thread exemption flag on top of that.
- **Input is a push/pop stack** that scripts must balance by hand.
- **A cutscene is a special thread in a single slot,** with three script hooks.
- **Verbs run as threads only through a helper,** which stops the previous verb's thread by hand.

### Owners

| Owner | Lives until |
|---|---|
| **the game** | the end (`main()`, the intro) |
| **a scene** | that scene is left |
| **an actor's current action** (a verb) | the actor gets a new action |
| **a cutscene**, or an `inputOff` block | it ends, or is skipped |

### The two rules

1. **Every entry point runs as a thread with an obvious owner.**
   - `main()` belongs to the game, a scene's `enter` to that scene, and a verb to the acting actor's action.
   - So any of them can simply wait. `Thread.start` is only for real parallel work, and the new thread **inherits** the owner of the code that starts it.
2. **When an owner goes away, its threads stop**, every thread it started included.

### What falls out, with no special cases

- **Room ambience:** a loop started in `enter` (the Alleyway neon, Dave's cooking) belongs to the scene and stops when the scene is left. A thread started in `exit()` belongs to the old scene too, so the "before or after `exit()`" question disappears.
- **Walking through a door:** the door's verb belongs to Delores's action, not to the room, so it survives the room change it causes. That's DeloresDev's "spare the caller" rule, for free.
- **A new click cancels the old verb,** because the actor's action is replaced. That's DeloresDev's `_verb_tid` handling.
- **Cross-room flows** (the intro, the credits) belong to the game. That's the only real use of `startglobalthread`.
- **`breakwhilerunning(startthread(f))`** becomes just `f()`, since the caller can already wait.

### Cutscenes and blocking input are the same idea

**A cutscene is an owner that blocks the player while it's alive.**
- **The input lock is derived, not a stack:** input is off whenever a blocking owner exists, and comes back when it ends, even if a script errors.
- **Skipping (ESC)** stops the cutscene's threads, everything it started included, then runs its `on_skip` cleanup if it has one.
- **`inputOff(code)`** is the same mechanism, except it can't be skipped and the UI stays visible.

**Thread pausing goes away.** DeloresDev pauses global threads during a cutscene, but its only global threads are the intro, the credits and an inventory slide, and its idle loops check `inCutscene()` themselves.

### Porting DeloresDev scripts

| DeloresDev | Here |
|---|---|
| `startthread(f)` | `Thread.start(f)`, inheriting the owner |
| `startglobalthread(f)` | start under the game (rare) |
| `breakwhilerunning(startthread(f))` | `f()` |
| `cutscene(body, override)` | `Cutscene.run(body, on_skip)` |
| `inCutscene()` | `Cutscene.is_running()` |
| `cutsceneDoOverride()` | `Cutscene.skip()` |
| `cutsceneCanOverride(state)` | `Cutscene.set_skippable(state)`, on the running cutscene only: a call before `cutscene(...)` moves to the body's first line |
| `inputOff(@{ ... })` | `Thread.with_input_off(function(): ... end)` |
| `threadpause*`, `threadpausable` | dropped |
| `inputState(INPUT_PUSH/POP)` around a sequence | dropped: the owner's lifetime does it |

### What it costs

- **In elm-zak:** each thread carries an owner, replacing `isGlobal`. This is the "named thread groups" idea already recorded in `../elm-zak/design/Zak Public API.md`, with its open question settled: a new thread inherits its group. The host needs to:
  - start a thread under a given owner;
  - stop an owner's threads;
  - ask whether an owner still has threads.

  No pausing to add.
- **In the engine:**
  - `main`, `enter` and verbs run as owned threads;
  - leaving a scene stops that scene's owner;
  - a new sentence replaces the actor's action;
  - the input lock is "a cutscene or `inputOff` is running": hide the hover text, ignore clicks.

### What we give up

- **Behavior relying on global threads being paused during a cutscene.** No ported script needs it so far.
- **Frame-by-frame matching with TWP's scheduler.** We don't match it today either.

Dropping threads altogether (timelines, callbacks) was considered and rejected: adventure scripts read best as "do this, wait, do that", which is what coroutines give.

### Proposed order of work

One phase at a time, with a review after each.

1. ~~**Owners in elm-zak:** replace `isGlobal` with an owner on every thread, inherited by `Thread.start`. Host API to start under an owner, stop an owner, and ask whether an owner has threads.~~ **Done** (2026-10-08): `Zak.ThreadOwner` (a host-chosen string; Zak names none), `startThread`, `stopThreads`, `hasThreads`, `setThreadOwner`. `Thread.start_global` and `stopLocalThreads` are gone. The engine runs everything under one owner, `Engine.localThreads`, until phase 2.
2. ~~**Owned entry points in the engine:**~~ **Done** (2026-10-08):
   - `main` under the game, `enter` under its scene, verbs under the acting actor's action (`Engine.gameThreadsOwner`, `sceneThreadsOwner`, `actionThreadsOwner`);
   - a new sentence, or a walk the player clicks, replaces the action;
   - leaving a scene stops it (`Scene.enter_from` right away, `Scene.runExit` after `exit`);
   - the `Thread.start` wrappers in `Delores/` that only existed because entry points couldn't wait are gone (`Boot.zak`'s `main`, `_on_trigger`, the Alleyway valve).

   The one-frame delay on `_is_talking`/`_is_walking` was already fixed (`expectLiveState`).
3. ~~**The input lock (`inputOff`):**~~ **Done** (2026-10-09):
   - `Thread.with_input_off(body)` (`Shared/SystemHelpers.zak`) runs `body` as a thread owned by `Engine.inputOffThreadsOwner` (`"input_off"`), through the engine native `_start_input_off`, and the caller joins it. It's defined in Zak, as `Thread.wait_while_walking` was then, because an engine native can't add a field to Zak's own `Thread` namespace;
   - input is off while that owner has threads (`Engine.isInputLocked`): `Main` ignores clicks and drops the hover text and the verb pop-up;
   - first use: the Alleyway valve's `verb_turn`.

   The caller joins the body's thread rather than waiting for the owner to have no threads, because a nested block would then wait for the outer block, which is waiting for it. For that, `Zak.startThread` now gives back the new thread's id, as `Thread.start` does.
4. ~~**Cutscenes.**~~ **Done** (2026-10-27). A first version (2026-10-20) was reverted: Zak threads could only wait on Zak things (time, other threads), so `Cutscene.run` had to be Zak source inside Elm, and its state a hidden Zak global, as the `Thread.wait_while_*` helpers already copy the actors' state into Zak (`expectLiveState`). The thread model changed first, in four steps, one at a time:
   1. ~~**elm-zak:**~~ **Done** (2026-10-20):
      - waits the host defines (`Zak.nativeWaitingFunction`, `Zak.Wait`, checked by `Zak.tick`), as TWP's `breakwhile*` are engine conditions it checks every frame (`syslib.cpp:222-234`, `task.h`);
      - a thread exists from its first instruction, as TWP adds it to `_threads` before running it;
      - stopping a running thread ends it at its next wait, where it used to do nothing. TWP's `stopthread` stops it at once (`thread.cpp:119-122`), but a Zak thread only stops running at a wait.

      Here, only the `Zak.tick` calls changed.
   2. ~~**The engine's waits for walking, talking and animating:**~~ **Done** (2026-10-20): `Thread.wait_while_walking(actor)`, `Thread.wait_while_talking(actor)` and `Thread.wait_while_animating(actor)` are host waits, read from the actors in the model (`Engine.Actor.stillWaiting`; since 2026-10-21, a condition reading the actor in the game Zak's world carries, `Engine.Natives.Thread`, `design/TWP-like Model.md`), replacing the Zak helpers of the same names in `SystemHelpers.zak`. They were first named `Actor.wait_while_*`, since the engine couldn't add to Zak's `Thread` namespace; elm-zak now merges a host's `Thread` into its own (`8cd9af9`), and the names went back to `Thread`, since what waits is the thread, not the actor. `expectLiveState` stays, for the queries (`Actor.is_walking` right after `Actor.walk_to`), which still read the flags stamped on the actor's table. `Thread.wait_while_sound` is still a Zak helper.
   3. ~~**`Thread.with_input_off` in Elm**, without its Zak half.~~ **Done** (2026-10-22, after the TWP-like rewrite, `design/TWP-like Model.md` C.1): a waiting native in `Engine.Natives.Thread`. It starts `body` under the input-off owner and waits while that one thread runs, with elm-zak's new `Zak.isThreadRunning`, the check `Thread.join` waits on. `_start_input_off` and the Zak half in `SystemHelpers.zak` went.
   4. ~~**Cutscenes**, in Elm.~~ **Done** (2026-10-27), in three steps:
      1. **The player's input as a type:** `Engine.Game.input` gives `InputOn`, `Yacking`, `Cutscene` or `InputOff`, worked out each time from what's running, never stored, so a failed or stopped thread can't leave it stale. A conversation wins, since its choices take the clicks (DeloresDev's opening runs Natalie's yack inside a cutscene); then a cutscene, which a `Thread.with_input_off` inside it doesn't change, as TWP's `inputOff` does nothing during a cutscene. `Game.is_input_off()` is anything but `InputOn`, so idles stop during cutscenes too. `Main` hides the inventory row for `Yacking` and `Cutscene`, and the options button for `Cutscene` and a `Thread.with_input_off` block (`Main.optionsButtonShown`), as DeloresDev's `_startCutscene` hides its gear (`showGearIcon(NO)`).
      2. **`Engine.Cutscene`:** the game stores only the running cutscene (`Game.cutscene`): the thread it lasts as long as, and the `on_skip` it hasn't run. It's stored before the body's thread starts, so the body already sees it running, and a skip before the body's first wait isn't undone. As in TWP, the cutscene lasts as long as its body, not as long as its owner has threads (unlike `with_input_off`): `settle`, every frame before the scripts run, ends it once that thread has, stopping what the body left running. `Cutscene.run(body [, on_skip])` waits while it's stored; a nested one, or one during a conversation, is an error (DeloresDev ends the conversation instead; not needed so far). ESC and `Cutscene.skip()` skip at once, not on the next frame: they end a running conversation (DeloresDev's `_overrideCutscene`), stop the cutscene's threads, silence everyone, so a line the body started doesn't play on over `on_skip`'s, and start `on_skip` under the same owner, which the cutscene then lasts as long as. With no `on_skip` left, a skip does nothing.
      3. **First use:** `Diner.delores_dance`, ported from `deloresDance` with its `DeloresDancingAnimation` costume, started by the Diner radio's and the SheriffsOffice radio's `verb_dance`; turning the SheriffsOffice radio off ends it, as its `stateChange` does. It needed `Actor.set_costume` to make the actor stand, as TWP's `Object::setCostume` does (`object.cpp:600`): Delores was left playing `airpunch`, which her own costume doesn't have, and drew nothing.

      Since 2026-10-27, `Cutscene.set_skippable(bool)` is `cutsceneCanOverride`: ESC asks it, `Cutscene.skip()` doesn't, as DeloresDev's key handler asks and `cutsceneDoOverride()` doesn't. It's kept on the running cutscene, not in a global as `_can_override_cutscenes` is, so each cutscene starts skippable; `doOpening`'s call before its `cutscene(...)` becomes the body's first line. The opening needs it partway through: `Natalie.yack` turns ESC off once Delores is in the Nickel, where `on_skip` would only replay what's on screen.

      Not yet: TWP's "can't skip" cue, a cutscene ending a conversation it starts in, and following the selected actor with the camera when a cutscene ends.
5. ~~**Doc cleanup:**~~ **Done** (2026-10-09): `design/Doors.md`'s threads section (the doc was deleted on 2026-11-03) describes owners instead of the dropped "thread mark", and the comment over `Boot.zak`'s `main` no longer describes the scene-entry transitions nothing uses.
6. ~~**A thread the scene owns, from anywhere:**~~ **Done** (2026-10-19): `Scene.start_thread(fn)` starts `fn` under the current scene's owner and gives back its id, as DeloresDev's `startthread` gives its thread to the room whoever starts it ("the thread will be killed when leaving the current room"). Used for:
   - the Bathroom's flush, from `verb_flush`. A click during the flush used to stop it, leaving `toilet.in_use` set, so every later flush said "It's in use.";
   - the Nickel's typing, back to DeloresDev's shape: `start_typing` restarts the paper's thread and `stop_typing` stops it, where the port used to keep one thread from `enter` that paused while Natalie wasn't typing.

   Next to use it: the SheriffsOffice's jail door (`openJailDoor`, `closeJailDoor`) and the BookStore's ladders (`moveLadder`), both started from verbs, which disable walkboxes or make the object untouchable until their slide ends.

### Open decisions

- **How scripts name an owner** when they need a different one from the caller's. Settled in phase 1 at the Zak level: `Thread.start_global` is gone, and a host adds its own native calling `Zak.startThread` with the owner it wants. The engine offers `Scene.start_thread(fn)` (phase 6) and `Thread.with_input_off(body)`. Still open: one for the game (say `Game.start(fn)`), when something needs it.
- **The door autoclose** (`exit_scene_from_door` in `DoorHelpers.zak`) belongs to the new scene: `Scene.enter_from` changes the scene at once, as DeloresDev's `enterRoom` does (`design/TWP-like Model.md`, B.4.5), so `Scene.start_thread` right after it gives the thread to the scene just entered, and a click no longer cancels it.
- **Can `exit` wait?** No: its scene is about to stop. But a wait in `exit` isn't an error any more: it runs as one of the scene's threads, stopped with them right after, so it silently ends at its first wait. Open (`design/TWP-like Model.md`, "Open questions").
- **What owns a background character's routine** that isn't tied to a room, if one ever appears. The game, for now.
- **Saving:** neither reference saves threads. If this engine adds savegames, restart room loops on load rather than serialize threads.

## Background

### Threads

#### DeloresDev

**The API** (`debug_functions.html`, `threads.html`):
- `startthread([this_table,] fn, [args...])` and `startglobalthread(...)` both return a thread id.
  - You pass the function, not a call to it.
  - The only lifetime rule in the docs: "If the `startthread(...)` form is used, the thread will be killed when leaving the current room." *(Inferred:* a global thread survives a room change.)
- `stopthread(tid)`, `threadrunning(tid)`, `threadid()` (the current thread's id).
- `threadpause(tid, state)`, `threadpauseglobal(state)` ("pauses or unpauses all global threads"), and `threadpausable(tid, state)` ("so when a cutscene pauses threads, some can be immune").
- `breakhere(frames=1)`: "Only threads started with startthread() can have break commands."
- `breaktime(duration)` and `breaktime(from, to)`, a random wait. `breaktime(0.0)` waits one frame.
- The `breakwhile*` family: `breakwhilerunning(tid)`, `breakwhiletalking([actor])`, `breakwhilewalking(actor)`, `breakwhileanimating(...)`, `breakwhilesound(sid)`, `breakwhileinputoff()`, `breakwhileyacking()`.
  - There's also a `breakwhile($a)` macro, `while($a) { breaktime(0.5) }` (`Defines.dinky:56`).
  - There is no `breakwhilecutscene` in DeloresDev's scripts or docs.

**Usage counts in `Scripts/`:**

| Call | Count |
|---|---|
| `breaktime` | 175 |
| `startthread` | 69 |
| `breakwhiletalking` | 54 |
| `breakwhileanimating` | 32 |
| `breakwhilewalking` | 28 |
| `breakwhilerunning` | 7 |
| `startglobalthread` | 6 |
| `breakwhilesound` | 5 |
| `breakhere` | 0 |

**Global threads are rare,** with three purposes, all *(inferred)* to be things that must outlive a room change:
- the intro `doOpening`, which moves through several rooms (`Boot.dinky:141,195`, `StartScreen.dinky:96,108`);
- `debugShowCredits`, which calls `enterRoom(Ending)` itself (`Ending.dinky:196`);
- the `slideInventory` UI animation (`UIHelpers.dinky:290`).

**Local thread patterns:**
- **Room ambience started in `enter()`:** endless loops such as `startthread(daveCooking)` and `startthread(animateFireball)` (`Diner.dinky:183-184`), and others in QuickiePal, PostOffice and SheriffsOffice.
- **Every verb runs as its own local thread:** `actor._verb_tid <- startthread(noun1, noun1[verb], noun2)` (`SystemHelpers.dinky:803-816`). The previous verb thread is stopped first (`:684`).
- **Per-actor helpers:** blinking, reaching and idling (`ActorHelpers.dinky:94-124`, `IdleHelpers.dinky:87`).
- **Fork and wait:** `breakwhilerunning(startthread(rollCredits))` (`Ending.dinky:189`).
- **Single-instance threads:** `x = stopthread(x)` then `x = threadid()` (`QuickiePal.dinky:19-20`), or the `UNIQUE_THREAD` macro (`Defines.dinky:49`).

**`script name() { ... }`** appears in 29 declarations (for example `script daveCooking()`, `Diner.dinky:19`). It doesn't start a thread by itself: some are passed to `startthread`, others are called directly and start a thread inside. *(Inferred:* it only marks a function meant to run as a coroutine.)

**Rooms never stop threads themselves.**
- `_exitRoom` (`SystemHelpers.dinky:393-408`) clears hovers, closes the verb menu, stops local sounds and calls `room.exit()`. It stops no threads.
- Almost every room's `exit()` is empty, and none calls `stopthread`. The scripts rely on the engine killing local threads.
- **A thread can survive its own room change:** `exitRoomFromDoor` runs in a local verb thread, calls `enterRoom(room, to_door)`, and then carries on with `actorAt`, `actorFace` and `cameraFollow` (`SystemHelpers.dinky:1143-1158`). *(Inferred:* the thread that triggers the change is spared.)

#### TWP

**Classes** (`thread.h`):
- `ThreadBase` holds the wait counters (`_waitTime`, `_numFrames`), `_paused`, `_pauseable`, `_stopRequest` and the id.
- `Thread` adds `bool _global`.
- `Cutscene` is a separate subclass, kept in its own single slot, `TwpEngine::_cutscene`. It isn't in the `_threads` list.

**Ids:** threads and cutscenes share one counter, starting at 300000 (`resmanager.h:49`).

**`startthread` vs `startglobalthread`** differ only in that flag (`syslib.cpp:741-747`).
- **Arguments:** both take extra arguments (variadic).
- **First run:** the body runs synchronously until its first break (`syslib.cpp:89`).
- **No room is recorded:** a thread doesn't know which room started it.

**On a room change** (`twp.cpp`):
- **Order:** `enterRoom` calls `exitRoom(old)` first (`:1590`).
- **What `exitRoom` does,** in order (`:1678-1736`):
  1. stops sounds and talking;
  2. calls the old room's `exit()`, then the global `exitedRoom`;
  3. stops every non-global thread (`:1725-1731`).

  That's after `exit()` and before the new room's `enter()`. So threads started in `enter()` survive, and *(inferred)* threads started in `exit()` are killed.
- **The first room entry stops nothing** (`if (_room)`, `:1683`).
- **Cutscenes survive:** the running cutscene isn't in `_threads`.

**Waiting and scheduling:**
- **`breakhere` and `breaktime`** set a frame or time counter and suspend (`syslib.cpp:184-219`).
- **`breakwhile*`** queue a task that polls its condition every frame and resumes the thread once the condition is false (`syslib.cpp:221-235`, `task.h:50-59`).
- **Frame order** (`twp.cpp:491-680`):
  1. the cutscene;
  2. the threads, iterated over a copy, so a new thread is first updated next frame (it has already run synchronously);
  3. callbacks;
  4. the `breakwhile*` tasks.
- **During a dialog,** global threads aren't updated (`:628`).
- **Stopping:** `stopthread(id)` marks the thread dead, and it's removed on the next pass (`syslib.cpp:756-770`, `twp.cpp:626-639`).

**Savegames don't store threads** (`savegame.cpp`). `addCallback(duration, fn, args...)` is the saved alternative (`syslib.cpp:112-119`). After a load, the room is re-entered by force, which stops the local threads; *(inferred)* scripts restart their loops from `postLoad`.

#### This engine today

**Thread API in elm-zak:**
- `Thread.start(fn)` returns an id. The new thread gets the owner of the code that starts it (`ThreadOwner`), so a thread's descendants share its owner.
- The body runs synchronously until its first suspend. The thread exists from its first instruction (its owner has it during that first run too); one that never waits leaves nothing behind.
- **Waiting:** `Thread.wait_for(s)`, `Thread.join(id)` (= `breakwhilerunning`), and `Thread.wait_while(pred)`, which polls every tick.
- **Waits the host defines** (since 2026-10-20): a native built with `Zak.nativeWaitingFunction` makes its caller wait on a condition it gives back, a function of the world, true while the thread waits; `Zak.tick` checks it every tick, as TWP's `breakwhile*` tasks check theirs. Until 2026-10-21 the native gave back a named `Zak.Wait` and the host answered for it.
- **Stopping:** `Thread.stop(id)` ends a thread. A waiting one never resumes; a running one (the caller itself, or one further up the call chain) carries on to its next wait and ends there. Before 2026-10-20, stopping the running thread did nothing.
- **Owners, from the host:** `Zak.startThread owner fn args`, `Zak.stopThreads owner` (stops that owner's threads, by the same rule), `Zak.hasThreads owner`, and `Zak.setThreadOwner owner` for code running outside any thread.
- **The scheduler** (`Zak.tick`) resumes waiting threads in id order, at most once per tick.

**Only a thread can wait,** but every entry point is one now. The engine runs each as a thread with an owner (`Engine.Callback.run`, or `Zak.startThread` where it waits on the thread). Each owner is named in the `Engine` module that starts and stops its threads:

| Entry point | Owner |
|---|---|
| `main()` (`Engine.Boot.callMain`) | `Boot.gameThreadsOwner` (`"game"`) |
| a scene's `enter`, the game's `Game.on_entered_scene` and `Game.on_actor_entered` (`Scene.runEnter`, `Actor.runEnter`) | `Scene.sceneThreadsOwner id` (`"scene:4"`) |
| `Input.on_click`, `Input.on_verb_chosen`, `Inventory.on_drop`, `Game.on_actor_arrived` (the sentence and its verb) | `Actor.actionThreadsOwner id` (`"action:1000"`) |
| a trigger's `trigger_enter`/`trigger_leave` (`Trigger.runCrossing`) | the current scene |
| the body of `Thread.with_input_off(body)` | `Game.inputOffThreadsOwner` (`"input_off"`) |
| the body of `Cutscene.run(body, on_skip)`, then `on_skip` once skipped | `Cutscene.cutsceneThreadsOwner` (`"cutscene"`) |
| a conversation's `Game.on_yack_started` and its `{ }` code blocks (`Engine.Conversation`) | `Conversation.yackThreadsOwner` (`"yack"`) |

`exit` stays a plain call, run under its scene's owner. Code run outside any thread (the top level of the `.zak` files) is the game's (`Zak.setThreadOwner` at `Zak.init`).

**Actor waits:** `Thread.wait_while_walking(actor)`, `Thread.wait_while_talking(actor)` and `Thread.wait_while_animating(actor)`, engine natives added to Zak's `Thread` on host waits (`Engine.Natives.Thread`), as TWP's `breakwhile*` do: each gives back a condition reading the actor in the game Zak's world carries; an actor the game doesn't have ends the wait. They're first checked on the next frame, after the effects queued before them are applied. The last waits until the actor's animation settles: a non-looping one once played through (`Engine.Actor.settleIfFinished`, run by `Main` each frame), a looping one never. `Thread.wait_while_sound(sound)` is still a Zak helper (`Shared/SoundHelpers.zak`), on `Sound.is_playing`.
- They work right after `say_line`, `walk_to`, `set_state` or `play_animation`: `say_line`, `set_state` and `play_animation` change the game at once, and `Actor.is_talking`, `Actor.state` and `Actor.is_animating` read it (`Engine.Natives.Actor`); `walk_to` starts the walk at once too, and `Actor.is_walking` reads it. `Actor.position` reads the game, so it follows a `place_at` at once.

**Room change:** `Scene.enter_from(door)` runs the old scene's `exit` and the game's `Game.on_exited_scene`, then stops the old scene's threads (`Scene.runExit`, from `src/Engine/Natives/Scene.elm`), so a thread started in `exit` dies with its scene too, before the new scene's `enter` starts.
- **Survivors:** the door's verb belongs to the actor's action, not the scene, so it carries on (DeloresDev's `exitRoomFromDoor`). The door autoclose it starts right after belongs to the new scene (`Scene.start_thread`).
- **A new sentence or a clicked walk** stops the selected actor's action (`Main.cancelAction`); a script's own walk doesn't.

**`Thread.start` uses in `Delores/`,** all real parallel work now:
- `actor_quick_reach` in `ActorHelpers.zak` (the action's);
- Dave's cooking and the fireball in Diner's `enter`, the neon flicker in Alleyway's (the scene's).

**Fixed (2026-10-21):** `Main` used to ignore a click while `pendingChanges` wasn't empty, and `tickZak`, the last step of a frame, could leave changes there from running threads (Dave's loop), so a click right after such a frame was dropped. The queue is gone (`design/TWP-like Model.md`, B.5).

### Blocking input: `inputOff(code)`

**DeloresDev** (`gamesystem_callbacks.html`, implemented in `SystemHelpers.dinky:738-748`): "Turns the input off, runs the code, and then back on ... for short sequences you don't want the player to interrupt."
```
cancelAllInteractions()
inputState(_INPUT_KEYS|INPUT_PUSH)
breakwhilerunning(startthread(code))
inputState(INPUT_POP)
```

**What follows from that code:**
- It runs `code` as a child local thread and waits for it, so *(inferred)* it must itself be called from a thread.
- The keyboard stays on, global threads aren't paused, and there's no override.

**Usage:** 20 calls, all with a closure (`inputOff(@{ ... })`).

**Input states** (`defines.html`) form a stack:
- `INPUT_ON` turns everything on;
- `INPUT_OFF` turns the mouse and cursor off but keeps the keyboard;
- `_INPUT_ALL_OFF` turns the keyboard off too;
- `_INPUT_PUSH` and `_INPUT_POP` push and pop the stack.

**`cancelAllInteractions()`** (`SystemHelpers.dinky:760-766`) cancels the current sentence and any drag, closes the verb menu and clears hovers.

**Idle loops** skip a turn while `inCutscene() || isYacking() || inputState() == INPUT_OFF` (`IdleHelpers.dinky:91`). Ours (`Shared/IdleHelpers.zak`, 2026-10-26) ask `Game.is_input_off()`, which covers a conversation and a `Thread.with_input_off` block: a cutscene has to make it true too once cutscenes are ported, or Delores idles through them.

**TWP:**
- **During a cutscene,** `inputOff` does nothing, and `inputOn` changes the input state the cutscene will restore when it ends (`syslib.cpp:600-623`).
- **`inputVerbs` exists only in TWP;** DeloresDev has no such call.

**This engine:** `Thread.with_input_off(body)` (phase 3 above). Unlike DeloresDev's, it has no bare `inputOff()`/`inputOn()` pair, and input stays off while any thread the body started is running, not only the body. The Alleyway valve's `verb_turn` uses it.

### Cutscenes

#### DeloresDev

**The API** (`cutscenes.html`, which mirrors the doc comments in `CutsceneHelpers.dinky:9-55`):
- `cutscene(body[, override])` and `inCutscene()`.
- `cutsceneDoOverride()`: "OK to call ... at the end of cutscene body to force clean-up code."
- `cutsceneCanOverride(state)` turns skipping on or off (`CutsceneHelpers.dinky:64-67`). For example, `StartScreen.dinky:12` and `Natalie.yack:34` turn it off.

**Script hooks the engine calls,** all in `CutsceneHelpers.dinky`:
- **`_startCutscene` (`:23-29`):** `inputState(INPUT_OFF|INPUT_PUSH)`, `refreshUI(1)`, `_cancleAllHovers()`, `showGearIcon(NO)`, `threadpauseglobal(YES)`.
- **`_endCutscene` (`:40-47`):** `inputState(INPUT_POP)`, `cameraFollow(selectedActor)`, `refreshUI(0)`, `threadpauseglobal(NO)`, `showGearIcon(YES)`, and turns skipping back on. It runs after the override block, if there is one.
- **`_overrideCutscene(state)` (`:57-62`):** ends a running dialog (`endYack()`), then turns skipping off.

**What follows:**
- **Only global threads are paused.** *(Inferred:* local room loops such as `daveCooking` keep running.)
- **Dialogs:** starting a cutscene inside a dialog ends the dialog, and skipping during a dialog kills it (`cutscenes.html`).

**Skipping:** ESC in `_keyDown` calls `cutsceneDoOverride()` if `inCutscene()` and skipping is allowed (`SystemHelpers.dinky:556-560`).

**Usage:** 13 `cutscene(` calls:
- 7 in `Inventory.dinky`;
- 1 each in QuickiePal, BookStore, StartScreen, Bathroom, Diner and Ending.

Only 3 have an override block (`StartScreen.dinky:31`, `Diner.dinky:169`, `BookStore.dinky:418`). Diner's `deloresDance` (`Diner.dinky:136-174`) ends its body with `cutsceneDoOverride()`, so its cleanup block always runs. Cutscenes are started from verb threads, or from global threads for the intro and the ending.

#### TWP

**`cutscene(fn[, override])`** (`syslib.cpp:446-484`) puts a new `Cutscene` in the single `_cutscene` slot and runs its body synchronously until the first break. Then it suspends the calling thread until the cutscene is over.

**When a cutscene starts** (constructor, `thread.cpp:124-149`):
- it saves the input state, the cursor's visibility and the followed actor;
- it turns input and the cursor off;
- it pauses the global threads that can be paused. Local threads keep running.

**State machine** (`thread.cpp:210-297`):
- **Normal end:** once the body finishes, the cutscene ends.
- **Override:** it abandons the body's coroutine, runs the override closure in a new thread, waits for it, then ends.

**When it ends** (`thread.cpp:173-195`):
- it restores the input state and the cursor;
- it follows the **currently** selected actor, which can switch rooms, with the full exit/enter sequence;
- it resumes the global threads, calls the `onCutsceneEnded` script callback, and resumes the calling thread.

**Other details:**
- **Nesting:** there's a single slot, so an inner cutscene overwrites the outer one. *(Inferred:* nesting is effectively unsupported.)
- **HUD:** the HUD and actor switcher are hidden during a cutscene (`twp.cpp:558-562`).
- **Saving:** saving and loading are blocked during a cutscene (`twp.h:122-124`).
- **Skipping:** ESC calls `skipCutscene()` (`twp.cpp:2092-2100`). Without an override it only shows a "can't skip" cue *(inferred from the name)*.

#### This engine

`Cutscene.run`, `Cutscene.skip`, `Cutscene.set_skippable` and `Cutscene.is_running` (phase 4, step 4), skipped with ESC. The dance (`Diner.delores_dance`) is the first one ported.

### Global and room-scoped state

**DeloresDev:**
- **Root-table slots:** its macros expand to prefixed root-table slots (`Defines.dinky:22-32`):
  - `GLOBAL(x)` → `::_g_x`, `ROOT(x)` → `::_r_x`, `SETTING(x)` → `::_s_x`, `YACK(x)` → `::_y_x`;
  - they're declared with `<-` at file level (`Globals.dinky`, `Settings.dinky`).
- **File-level `local`** is visible to that file only (`dinky_variables.html`).
- **Room tables live for the whole game,** so their fields persist across visits: `first_time` in `Diner.dinky:12,190`, and the `enter_at_time`/`exit_at_time` stamps in `SystemHelpers.dinky:368,402`.

**TWP:** globals live in the root `g` table and are saved; room, object and actor tables persist and are saved with their fields (`savegame.cpp`).

**This engine:** Zak globals (`define_scene`, `define_actor`, `const`) and long-lived heap tables already give the same behavior. Thread closures capture variables by reference, so a loop sees live scene state. Nothing to do here for now.
