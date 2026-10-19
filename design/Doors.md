# Doors

How DeloresDev's doors work, what this engine ports, and what's still open. This is a working design log, like the other `design/` docs.

**Sources:** DeloresDev's scripts in the local checkout (`~/Projects/DeloresDev/Scripts/`): mainly `Helpers/SystemHelpers.dinky` (**SH**) and the room files; room data in `Wimpy/*.wimpy` (converted to `Game/Scenes/*.json`).

## Current status

| Piece | Where |
|---|---|
| Object state (the engine side) | `Actor.set_state(object, state, instant = false)` / `Actor.state(object)`, `initial_state` in a definition. `Actor.animation` is `Maybe { name, playback }`, with `Playback = Playing { startTime, loop } \| Settled` (`src/Engine.elm`, `src/Engine/Actor.elm`) |
| Door behavior | `Game/SystemHelpers.zak`: `_base_door`, `define_object` (`is_door`), `_to_door`, `exit_scene_from_door` |
| Wired doors | Diner `MainStreetDoor` ↔ MainStreet `dinerDoor` |
| Street exits | MainStreet `AStreetDoor` ↔ AStreet `mainStreetDoor`, MainStreet `alleywayDoor` ↔ Alleyway `MainStreetDoor` (`verb_walk_to` → `exit_scene_from_door`) |
| Room threads | Leaving a room stops the threads the scene owns (`Engine.sceneThreadsOwner`, from `Scene.enter_from` and `Scene.runExit`), as TWP does; the door's verb belongs to the actor's action and carries on |
| Interactivity | `Actor.set_interactive(object, bool)` / `Actor.is_interactive(object)` (DeloresDev's `objectTouchable`). Setting the state to `GONE` also makes an object non-interactive, one-way. MainStreet's `bankDoor` is ported and made non-interactive on entry, since there's no `Bank.open` yet |
| State constants | `OPEN`, `CLOSED`, `GONE` in `Game/Helpers.zak`, imported first in `Boot.zak` (they play the role of DeloresDev's `Defines.dinky`) |
| Room change | `Scene.enter_from(door)`: places the selected actor at the door's use position, facing away from it. The camera snaps onto her, then follows (`Camera.at` + `Camera.follow`, as TWP's `follow` on a room change) (`Main.elm`, `SceneEnterFrom`) |

A door walks through this sequence:
1. It starts **closed**, and its default verb is **open**. The hover text reads "Open door".
2. Clicking it walks there and opens it, together with the door on the other side. The default verb becomes **use**, and the hover shows its `verb_use_desc` ("Leave the Diner").
3. Clicking again walks there and cuts to the other room at once, with no transition. The actor arrives in front of the other door, which is shown already open, and takes a 4 px step into the room.
4. 0.1 s later that door closes, and its pair back in the room she left closes with it.

## How DeloresDev does it

- **A door is an ordinary `DEFINE_OBJECT`** with `door_verbs = YES`. `_initObject` (SH:126-223) adds whatever the door doesn't define itself (`!in object`):
  - `state` "closed" (or "default" with `no_animation`);
  - `default_verb` "verb_open" (or "verb_use" with `no_animation`);
  - `autoclose` YES, and `reach` REACH_MED;
  - `verb_open` / `verb_close`, which change this door **and** its `to_door()`, set each one's `default_verb`, and play `door_sound` or `doorOpen`;
  - the `okverb_open` / `okverb_close` / `okverb_use` checks;
  - `verb_use`, which calls `exitRoomFromDoor(this, to_door())` when the door is open;
  - a chained `stateChange()` that keeps `default_verb` in step with the state.
- **`to_door = @Room.door`** is a lazy thunk, because the other room isn't defined yet when this one is.
- **`exitRoomFromDoor(from, to)`** (SH:1143-1171):
  1. `to.state = "open"`;
  2. `enterRoom(room, to)` + `actorAt(actor, to)` + `actorFace(DIR_FLIP)` + `cameraFollow`;
  3. `to.enteredUsing()` if the door defines it, else `actorWalkForward(actor, to.walk_forward ?: 4)`;
  4. with `autoclose`, a thread that runs `to.verb_close()` after `breaktime(0.10)`.

  There's no fade.
- **Entering a room re-applies every object's state instantly.** `_enterObject` calls `objectState(obj, obj.state, INSTANT)` (SH:453), which shows the **last** frame. That's why a door's `closed` animation, which starts on the open picture, rests closed.
- **Street exits** have no door art and no door verbs. They use `VERB(walkto) { exitRoomFromDoor(this, AStreet.mainStreetDoor) }` with `default_verb = "verb_walkto"` (MainStreet.dinky:78-85).
- **Locked doors** have no generic mechanism. The patterns are:
  - a verb that just says a line (Alleyway's `dinerBackDoor`);
  - `objectTouchable(this, Bank.open)`;
  - a `VERB_PRE(open)` that returns NO (Nickel);
  - a fully custom jail door (SheriffsOffice).

## Decisions for this engine

1. **`is_door = true`**, not `door_verbs`: the flag gives a door much more than its verbs.
2. **`_base_door`** works like `_base_actor`. `define_object` clones it and copies the definition's own fields on top, so whatever a door defines itself wins, which is DeloresDev's `!in object`. Objects that aren't doors are unchanged.
3. **`to_door` is a zero-argument function** (`function(): return MainStreet.dinerDoor end`), called without arguments by `_to_door`, like the real thunk.
4. **Object state is engine-owned** (`Actor.set_state` / `Actor.state`). It is not Zak sugar over `play_animation`. `Settled` is only reachable through `set_state`, as with DeloresDev's `objectState`/`playAnimation` split. Objects don't need a re-apply on room entry: every room's actors stay in memory, so a door's state survives while nobody's looking.
5. **No `stateChange` hook.** Open and close set both doors' `default_verb` themselves, which is all `stateChange` does for doors.
6. **No transition on a door:** an instant cut, as in DeloresDev. `Scene.transition` (the Blinds FX) is still there, but no scene uses it now, the game's first entry included.
7. **Street exits go through `exit_scene_from_door` too.** The arrival exit is only set open if it's a door (`"verb_open" in to`, DeloresDev's `to_door?.verb_open` check), and it only closes behind if it autocloses. An exit states `default_verb = "verb_walk_to"` itself, standing in for `registerVerbs`.
8. **`Actor.state` reads a stamped field.** Like `Actor.position`, it reflects a `set_state` from the next engine call on, not later in the same call. Doors only read it on later clicks and hovers.

## Sliding doors

DeloresDev's two Quickie Pal doors open by themselves: a door with `door_trigger = @doorTrigger` gets callbacks on that trigger from `_initObject` (`SystemHelpers.dinky:136-147`), which open the door when the selected actor walks in and close it when she walks out. Those callbacks call the door's ordinary `verb_open`/`verb_close`, so the door on the other side and the sliding sound follow too. TWP has no such thing: its sliding doors open with the Open verb (`openSlidingDoors`).

Here a scene defines the trigger with `door_trigger(name, door)` (`SystemHelpers.zak`), `door` being a zero-argument function like `to_door`, and the trigger arms itself on entry like any trigger with `trigger_enter`/`trigger_leave`. DeloresDev's callbacks move `quickiePalDoor` by name, whichever door set them up; it works only because both doors have that name. Here each trigger moves its own door.

Arriving through a sliding door, the actor lands inside its trigger: enter fires on the first frame (the door is already open), then the autoclose shuts it 0.1 s later while she still stands there. It opens again once she walks out and back in. DeloresDev arrives through the same `exitRoomFromDoor`, so it likely does the same; not checked against it.

## Leaving a scene stops its threads

TWP's `exitRoom` stops every thread not started as global ("stop all local threads", `engines/twp/twp.cpp:1725`). A room's endless loops, like Alleyway's neon flicker, therefore end when you leave, and don't stack up on every visit.

Here every thread has an owner (`design/Cutscene.md`). A scene owns its `enter` and the loops it starts, so leaving the scene stops them: `Scene.enter_from` stops them right away, and `Scene.runExit` stops them again after the old scene's `exit`, so a thread started in `exit` dies too.

**The door's own thread survives.** In DeloresDev, `exitRoomFromDoor` carries on after `enterRoom`, and its `startthread(autoclose)` outlives the room change. Here the door's verb belongs to the actor's action, not to the scene, so it carries on after `enter_from`, and the autoclose thread it starts is the action's too. A new click cancels the action, so a click within the autoclose's 0.1 s wait leaves the door open (accepted for now). `Scene.start_thread` can't give it to the new scene yet, since `Scene.current()` changes only once the game applies `enter_from` (`design/Cutscene.md`, "The door autoclose").

## Deferred

- `reach`. (`no_animation` doorways are done: the CoronersOffice's door, the only one, stays in its `default` state and is always used, never opened; `_base_door` in `Game/SystemHelpers.zak`.)
- Sounds: there's no audio engine.
- **Saves don't keep object state** (`SaveGame.ActorState` has no `state`): a door left open comes back closed.
- **The hover text isn't cleared on a room change**: the last sentence stays until the mouse moves (DeloresDev clears it through `_cancleAllHovers`).
- `verb_ok_*` isn't checked on click yet (Verb phase 2), and no verb menu (`verb_use_text` "Enter"/"Leave").

## Don't port: likely DeloresDev bugs

- The fallback close sound is `doorOpen`, not `doorClose` (SH:200).
- `door_trigger` hard-codes `quickiePalDoor.verb_open()/verb_close()`, whatever door it's attached to (SH:141, 144).

## Known issues found along the way

- **MainStreet's walkboxes** seem to stop Delores short of the A Street exit when walking from the diner (reported, not investigated yet). The street exits were checked live by starting the game at the exit (a temporary `Boot.zak` change, reverted).
- **Fixed: the camera's resting position after entering a room varied from one page load to the next.** The camera started at the room's left edge and slid towards the actor at a `dt`-dependent speed, stopping at slightly different spots. It now snaps onto the arriving actor and follows with TWP's rule (`Engine.Camera`): a margin she can't get past, and inside it an easing toward her that settles centered on her feet once she stops, so the resting spot doesn't depend on frame timing either. An earlier port of that rule kept only the margin, so the camera stopped wherever she left it; a DeloresDev screenshot of CityHall's upper floor, centered on her feet, showed the difference.
