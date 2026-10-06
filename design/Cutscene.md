# Threads, Cutscenes and Input

How DeloresDev and TWP handle local and global threads, cutscenes and blocking input, what this engine does today, and a proposed order of work. It's a working design log, like the other `design/` docs. Nothing here is implemented yet beyond what "This engine today" describes.

**Sources:**
- DeloresDev, local checkout `~/Projects/DeloresDev`:
  - docs: `HelpDocsHtml/debug_functions.html` (thread API), `threads.html` (`breakwhile*`), `cutscenes.html`, `gamesystem_callbacks.html` (`inputOff`), `defines.html` (input states), `dinky_variables.html`;
  - scripts: `Scripts/Helpers/SystemHelpers.dinky`, `Scripts/Helpers/CutsceneHelpers.dinky`, `Scripts/Defines.dinky`, `Scripts/Rooms/*.dinky`.

  DeloresDev's engine source isn't public. Most of the HTML docs are one line of markup, so they're cited by file and entry, not line.
- TWP (`engines/twp` in ScummVM, master as of 2026-10-06), fetched with `gh`: `thread.{h,cpp}`, `syslib.cpp`, `twp.{h,cpp}`, `squtil.cpp`, `resmanager.{h,cpp}`, `task.h`, `savegame.cpp`, `genlib.cpp`.
- This engine: `../elm-zak/src/Zak/Internal/{Interpreter,Runtime}.elm`, `../elm-zak/src/Zak/Internal/Library/Thread.elm`, `src/Engine/Scene.elm`, `src/Main.elm`, `Game/*.zak`.

Points marked *(inferred)* are readings of the code or scripts, not something stated in them.

## Summary

- **Local vs global threads:** we already match both references. A local thread dies when its room is left; a global one survives. `Thread.start` and `Thread.start_global` exist, and `Scene.enter_from` stops the local ones.
- **What's missing:**
  - verbs that can wait: every DeloresDev verb runs as its own thread;
  - an input on/off switch;
  - pausing threads.
- **With those three in place,** `inputOff(code)` and `cutscene(body, override)` can be written in Zak, as DeloresDev writes them in its own scripts.
- **Global state** needs nothing: Zak globals and long-lived tables already work like DeloresDev's root-table slots.

## Threads

### DeloresDev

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

### TWP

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

### This engine today

**Thread API in elm-zak:**
- `Thread.start(fn)` and `Thread.start_global(fn)` (`Interpreter.elm:455-463`) return an id.
- The body runs synchronously until its first suspend. A thread that never waits is never stored.
- **Waiting:** `Thread.wait_for(s)`, `Thread.join(id)` (= `breakwhilerunning`), and `Thread.wait_while(pred)`, which polls every tick.
- **Stopping:** `Thread.stop(id)` removes a suspended thread. Stopping the running thread is a no-op.
- **`Zak.stopLocalThreads`** drops every suspended thread that isn't global (`Interpreter.elm:612-624`).
- **The scheduler** (`Zak.tick`) resumes suspended threads in id order, at most once per tick.

**Only a thread can wait.** Top-level code, verb bodies and `main()` raise `SuspendedNotAllowed` if they try, so they have to wrap the wait in `Thread.start`.

**Game helpers:** `Thread.wait_while_walking(actor)` and `Thread.wait_while_talking(actor)` (`Game/SystemHelpers.zak:261-269`).
- **Known bug:** `wait_while_talking` right after `say_line` returns at once. The line only starts when the effect is applied, so `_is_talking` is still false (`design/Inventory.md`). The same delay affects `walk_to` followed by `wait_while_walking`.

**Room change:** `Scene.enter_from(door)` calls `Zak.stopLocalThreads` before queuing the room change (`src/Engine/Scene.elm:765-782`).
- **Survivors:** the calling thread is running, not suspended, so it survives, as DeloresDev's `exitRoomFromDoor` needs. Threads started after the call survive too (the door autoclose, `SystemHelpers.zak:225-228`).
- **Timing gap with TWP:** our old room's `exit()` runs later, in `Main`'s `ChangeRoom` branch, after the threads were stopped. So a thread started inside `exit()` survives here, where TWP kills it. Nothing does that today.

**Thread uses in `Game/`:**
- the initial `Scene.enter_from` in `Boot.zak`;
- the door autoclose and `_actor_quick_reach` in `SystemHelpers.zak`;
- the neon flicker loop started from Alleyway's `enter`;
- the Alleyway valve verb.

No game code uses `Thread.start_global`.

## Blocking input: `inputOff(code)`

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

**Idle loops** skip a turn while `inCutscene() || isYacking() || inputState() == INPUT_OFF` (`IdleHelpers.dinky:91`).

**TWP:**
- **During a cutscene,** `inputOff` does nothing, and `inputOn` changes the input state the cutscene will restore when it ends (`syslib.cpp:600-623`).
- **`inputVerbs` exists only in TWP;** DeloresDev has no such call.

**This engine:** no input lock. The Alleyway valve has a `# inputOff(...) -- not ported` placeholder (`Alleyway.zak:177`).

## Cutscenes

### DeloresDev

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

### TWP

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

### This engine

**No cutscene support yet.** Diner's `verb_dance` is a stand-in for DeloresDev's `deloresDance` cutscene (`Diner.zak:188-198`).

## Global and room-scoped state

**DeloresDev:**
- **Root-table slots:** its macros expand to prefixed root-table slots (`Defines.dinky:22-32`):
  - `GLOBAL(x)` → `::_g_x`, `ROOT(x)` → `::_r_x`, `SETTING(x)` → `::_s_x`, `YACK(x)` → `::_y_x`;
  - they're declared with `<-` at file level (`Globals.dinky`, `Settings.dinky`).
- **File-level `local`** is visible to that file only (`dinky_variables.html`).
- **Room tables live for the whole game,** so their fields persist across visits: `first_time` in `Diner.dinky:12,190`, and the `enter_at_time`/`exit_at_time` stamps in `SystemHelpers.dinky:368,402`.

**TWP:** globals live in the root `g` table and are saved; room, object and actor tables persist and are saved with their fields (`savegame.cpp`).

**This engine:** Zak globals (`define_scene`, `define_actor`, `const`) and long-lived heap tables already give the same behavior. Thread closures capture variables by reference, so a loop sees live scene state. Nothing to do here for now.

## Proposed order of work

One phase at a time, with a review after each.

1. **Verbs as threads.**
   - `_call_verb` runs the verb body in a local thread, and stops the actor's previous verb thread when a new sentence starts, as DeloresDev's `_verb_tid` does. That removes the manual `Thread.start` wrappers in verbs.
   - It also needs the one-frame delay on `_is_talking`/`_is_walking` fixed first, since "say, then wait while talking" becomes the common pattern.
2. **Input state.**
   - A host-side input on/off stack that `Main` honors: ignore clicks, hide the hover text and cursor.
   - A Zak native to push and pop it, and `cancel_all_interactions`.
   - Then port `inputOff(code)` into `SystemHelpers.zak`. The Alleyway valve gets its real version.
3. **Thread pausing, in elm-zak.**
   - Pause and resume all global threads.
   - A per-thread "can't be paused" flag (`threadpausable`).
   - `Thread.current()` (`threadid`) and `Thread.is_running(id)` (`threadrunning`).
   - Maybe `Thread.wait_for(min, max)`, the random form of `breaktime`.
4. **`cutscene(body, override)` in Zak,** built on 1-3:
   - start and end hooks like `CutsceneHelpers.dinky`;
   - ESC forwarded to a Zak `_key_down` to trigger the override;
   - `in_cutscene()` and `cutscene_can_override(state)`.

   Diner's `verb_dance` becomes the first real use.
5. **Doc cleanup:**
   - `design/Doors.md:15,63-69` still describes the dropped "thread mark" design;
   - `design/Zak Built-in Functions.md:371` says nothing reads `isGlobal`;
   - `Boot.zak:266-279` describes scene-entry transitions that Diner and MainStreet no longer use.

## Open decisions

- **Thread groups vs two kinds plus pausing.** elm-zak's design notes (`../elm-zak/design/Zak Public API.md:17-51`) favor replacing local/global with named thread groups (`Thread.start(fn, "dialog")`, `Zak.stopThreads`). The evidence above needs less:
  - two kinds of thread;
  - "pause the global ones" for cutscenes;
  - an exemption flag.

  The proposal is to keep the two kinds, add pausing, and park groups until a real need shows up. That changes a recorded elm-zak direction.
- **Stopping local threads after `exit()`,** as TWP does, or before it, as we do now. Matching TWP would mean stopping again after `runExit` without touching threads started after `enter_from` (the door autoclose), which is roughly the old thread-mark design. Not needed until a room starts a thread in `exit()`.
- **Nested cutscenes:** TWP doesn't support them. Do the same unless a ported script needs one.
- **Saving:** neither reference saves threads. If this engine adds savegames, it should restart room loops on load rather than serialize threads.
