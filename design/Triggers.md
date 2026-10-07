# Triggers

Triggers are invisible zones in a room that run script code when the selected actor walks in or out of them. This doc covers how DeloresDev and TWP implement them, what Dinky scripts actually use, and a proposal for this engine. It's a working design log, like the other `design/` docs. Nothing in the proposal is implemented yet.

**Sources:**
- DeloresDev, local checkout `~/Projects/DeloresDev`:
  - docs: `HelpDocsHtml/room_functions.html` (`addTrigger`, `removeTrigger`, `enableTrigger`), `actor_functions.html` (`isActorInTrigger`), `gamesystem_callbacks.html` (`_enterObject`), `gamesystem_comands.html` (`_triggerCallback`);
  - scripts: `Scripts/Helpers/SystemHelpers.dinky`, `Scripts/Defines.dinky`, `Scripts/Rooms/*.dinky`, `Templates/TRIGGERNAME.dinky`;
  - data: `Wimpy/*.wimpy`.

  DeloresDev's engine source isn't public, so its side comes from the scripts, docs and data. Most of the HTML docs are one line of markup, so they're cited by file and entry, not line.
- TWP (`engines/twp` in ScummVM, master as of 2026-10-07), fetched with `gh`: `roomlib.cpp`, `twp.cpp`, `actorlib.cpp`, `object.{h,cpp}`, `room.{h,cpp}`.
- This engine: `src/Engine/Scene.elm`, `src/Engine/Actor.elm`, `src/Main.elm`, `Game/SystemHelpers.zak`, `Game/Scenes/*.json`.

Points marked *(inferred)* are readings of the code or scripts, not something stated in them.

## What a trigger is

In both engines a trigger is an ordinary room object with `trigger: 1` in the `.wimpy` file (TWP's `otTrigger`, `room.cpp:37`; DeloresDev's `OBJECT_TRIGGER = 5`, `Defines.dinky:216`). Its hotspot rect is the zone. It's never drawn and never clickable.

Not to be confused with **animation sound triggers** (`triggerSound`, `_triggerSound`; TWP's `Object::_triggers` and `trig()`, `object.cpp:249-256`). Those are frame events in an animation and are unrelated.

## TWP

**Natives** (`roomlib.cpp`):
- `addTrigger(obj, enter[, leave])` (`:32-49`) stores two closures on the object (`_enter`, `_leave`), marks it as not inside (`_triggerActive = false`) and appends it to the room's `_triggers` list.
- `enableTrigger(obj, bool)` (`:110-124`) appends the object to that list or removes it. Enabling doesn't reset `_triggerActive`.
- `removeTrigger(obj | closure)` (`:315-341`) removes it from the list, found by object or by either of its closures.

**Queries** (`actorlib.cpp`):
- `actorInTrigger(actor, obj)` (`:306-316`): whether the actor's position is inside the zone.
- `triggerActors(obj)` (`:1018-1030`): every actor inside it.

**Detection:** `updateTriggers()` (`twp.cpp:2006-2040`) runs at the end of every frame's update (`:692`):
- **Only the selected actor counts** (`_actor`).
- **The test** is `Object::contains(pos)` (`object.cpp:507-510`): the actor's position (its feet), relative to the trigger's position, inside the hotspot.
- **Enter and leave fire only on a change** of that inside/outside state, which is `_triggerActive`.
- **A trigger starts as "not inside".** So an actor who arrives standing in one fires enter on the first frame.

**Callbacks:** `callTrigger` (`twp.cpp:1969-2004`) runs the closure in a new thread, `Thread("Trigger", false, …)`:
- the thread is local, so it can wait, and it's stopped on the next room change (`:1725-1731`);
- `this` is the trigger object;
- the selected actor is passed as an argument when the closure takes one.

**Room exit:** `exitRoom` clears `_triggers` (`twp.cpp:1684`) without calling any leave. So scripts arm their triggers again in every `enter`.

**Scaling triggers** are a separate mechanism, with no script involved:
- **Data:** a room's `scaling` can be a list of zones instead of one curve. The first is the room's base curve; the others name a trigger object (`{"trigger": "scalingBank", "scaling": […]}`, parsed at `room.cpp:340-355`).
- **Setup:** on room entry, every `otTrigger` object whose name matches a zone becomes a `ScalingTrigger` (`twp.cpp:1636-1640`). This doesn't depend on `addTrigger` or `enableTrigger`.
- **Detection:** the same `contains` test on the selected actor (`twp.cpp:2022-2038`):
  - entering switches the room's curve (`_room->_scaling`) to the zone's;
  - leaving switches it back to `scalings[0]`.
- *(Inferred)* the curve is the room's, so every actor in the room is scaled by it, not only the one inside the zone.

## DeloresDev

**Arming is automatic.** `_enterObject` (`SystemHelpers.dinky:432-440`) runs for every object on room entry, after `room.preEnter()` and before `room.enter()`. For every `OBJECT_TRIGGER` that has a `trigger`, `triggerEnter` or `triggerLeave` field it calls:
- `addTrigger(object)`;
- `enableTrigger(object, TRIGGER_ENTER|TRIGGER_LEAVE)`, or `enableTrigger(object, object.trigger_on)` when `trigger_on` is set.

**The API differs a little from TWP's** (`room_functions.html`):
- `addTrigger(trigger, func)` returns an id: *"Triggers need to be reset everytime roon.enter() is called."* That matches TWP clearing them on exit.
- `enableTrigger(trigger_id, state)` takes flags: `TRIGGER_OFF = 0`, `TRIGGER_ON = 1`, `TRIGGER_ENTER = 2`, `TRIGGER_LEAVE = 4` (`Defines.dinky:209-212`). So enter and leave can be enabled separately.
- `isActorInTrigger(actor, trigger)` (`actor_functions.html`).

**Dispatch is in script.** The engine calls `_triggerCallback(trigger, actor, code, state)` (`SystemHelpers.dinky:1093-1127`), which:
1. returns unless `actor` is the selected actor, or the trigger has `any_actor = YES`. *(Inferred)* so DeloresDev's engine reports every actor, unlike TWP's;
2. when the trigger has `once`, sets `trigger_on <- NO` and disables it;
3. calls the first one that exists:
   - `trigger(actor, state)`, with `TRIGGER_ENTER` or `TRIGGER_LEAVE`;
   - `triggerEnter(actor)` or `triggerLeave(actor)`, matching the state;
   - the `code` passed to `addTrigger`.

**Content shape** (`Templates/TRIGGERNAME.dinky`): a plain table in the room, not a `DEFINE_OBJECT`:
```
fireHydrantTrigger = {
    function triggerEnter(actor) { … }
}
```

**Sliding doors** (`SystemHelpers.dinky:136-147`): a door with `door_trigger` gets a `trigger(actor, state)` that opens it on enter and closes it on leave. Only QuickiePal uses it.

## What Dinky content actually uses

Counted over `Scripts/` in DeloresDev:

| Feature | Uses | Notes |
|---|---|---|
| `triggerEnter` / `triggerLeave` on a plain room table | 15 / 17 | This is nearly all of it. |
| `once = YES` | 1 | `MainStreet.WillieMeetTrigger` |
| `enableTrigger(obj, YES/NO)` | 9 | All in `BookStore` (the ladders). |
| `isActorInTrigger(actor, trigger)` | 5 | All in `SheriffsOffice`. |
| `trigger(actor, state)` | – | Only `door_trigger` sliding doors (QuickiePal). |
| `addTrigger`, `trigger_on`, `any_actor` | – | Only inside `SystemHelpers.dinky`; no room uses them. |
| `removeTrigger` | 0 | |

**In the rooms this repo has ported:**
- **MainStreet** has 12 trigger objects:
  - 4 are scaling triggers (`scalingBank`, `scalingCityHall`, `scalingParkLeft`, `scalingParkRight`);
  - 6 have code:
    - `fireHydrantTrigger` says a line, once;
    - `gasOffTrigger` sets `Alleyway.valve.position = "normal"` on leave. That's what resets the Diner fireball's "valve cranked" state;
    - `bulletTrigger`, `willieTrigger` and `greenFireHydrantTrigger` play flashbacks;
    - `WillieMeetTrigger` (`once`) starts the meet-Willie scene;
  - `cricketsArea1` and `cricketsArea2` have no code.
- **AStreet** has 8, of which 3 have code: `bookStoreTrigger`, `phoneTrigger` and `willieTrigger`. `bookStoreInsideLightsTrigger`, `bookStoreLampTrigger`, `triggerGrass`, `triggerGrass2` and `pergolaTrigger` have none.
- **Alleyway** has `abductionTrigger`, with no code.
- **Diner** has none.

## This engine today

- **The data is already there:**
  - `scripts/convert_wimpy.py` writes trigger objects as `kind: "Trigger"`, with their hotspot (`Engine.Scene.ObjectKind`);
  - `Actor.objectActor` (`src/Engine/Actor.elm`) turns them into object-actors that aren't interactive. So `Actor.absHotspot` works on them;
  - `_add_undefined_object` (`Game/SystemHelpers.zak`) gives each one a Zak table, when the script doesn't define it.
- **The behavior is missing:** nothing tests an actor against a trigger.
- **Scaling zones are thrown away:** `scalingCodec` (`src/Engine/Scene.elm`) keeps only the base curve.
- **The pattern to follow exists:** when an actor arrives, `Main`'s actor fold calls the Zak global `_on_actor_arrived` through `Actor.callGlobal`, and the resulting changes are applied next frame.

## Proposal

### Zak side

Keep DeloresDev's content shape, in Zak's naming. A trigger is a plain table field of the scene:
```
gasOffTrigger = {
    trigger_leave = function(self, actor):
        Alleyway.valve.position = "normal"
    end
},
```

- **Arming is automatic, as in DeloresDev.** Entering a room arms every `Trigger`-kind object whose table has `trigger_enter` or `trigger_leave`. There's no `add_trigger` native, because no content calls one.
- **New native `Scene.enable_trigger(trigger, on)`.** It becomes a `WorldChange` (`TriggerEnabled ActorId Bool`). Enabling resets the trigger to "not inside", so it fires enter again if the actor is standing in it. That differs from TWP, where `enableTrigger` leaves `_triggerActive` alone.
- **New global `_on_trigger(trigger, actor, entered)`** in `Game/SystemHelpers.zak`. The engine calls it the way it calls `_on_actor_arrived`. It ports `_triggerCallback`:
  - when the trigger has `once`, it calls `Scene.enable_trigger(trigger, false)`;
  - it runs `trigger_enter` or `trigger_leave` inside `Thread.start`. That makes it a local thread, as in TWP: the body can wait, and the thread is stopped on a room change.
- **Dropped,** because nothing ported or planned uses them: `any_actor`, `trigger_on`, the combined `trigger(actor, state)` form, `addTrigger`'s `code` argument, and `removeTrigger`.
- **Deferred:** `Actor.is_in_trigger(actor, trigger)`. Only SheriffsOffice uses it.

### Elm side

- **New `Engine.Trigger` module, built around one type:**
  - `Triggers`: each armed trigger's id, mapped to whether the selected actor is inside it;
  - `arm`: the triggers to arm on room entry;
  - `setEnabled`;
  - a pure `update : Vec2 -> Dict ActorId Actor -> Triggers -> ( List Crossing, Triggers )`, where `Crossing` is `Entered ActorId` or `Left ActorId`.

  The containment test is `Rect.isPointInside (Actor.absHotspot trigger) feet`. `feet` is the selected actor's `absAnchor`, the same point stamped as `_position`.
- **`Model.triggers`:**
  - re-armed in `ChangeRoom`, after the actors are placed and before `Scene.runEnter`, as DeloresDev arms them before `enter`;
  - the old room's triggers are dropped without a leave, as in TWP.
- **New frame step `updateTriggers`:**
  - it goes right after `applyChanges`, so teleports from `place_at` count;
  - for each crossing it calls `Actor.callGlobal "_on_trigger"`;
  - the resulting changes are applied next frame, as with arrival.
- **Only the selected actor counts,** as in TWP and in DeloresDev's default.

### Scaling triggers

Built on the same containment test, with no Zak involved:
- `Scene.scaling` becomes a base curve plus named zones, `{ base : Scale, zones : List ( String, Scale ) }`, and `scalingCodec` stops dropping the zones.
- Each frame, the selected actor's feet pick the room's active curve:
  - the curve of the zone they're in;
  - otherwise the base curve.
- Only MainStreet uses them, around City Hall, the Bank and the park.

### Tests

- **`Engine.Trigger`:**
  - enter fires once, and doesn't fire again while the actor stays inside;
  - leave fires once;
  - a disabled trigger stays silent;
  - an actor who starts inside fires enter on the first update;
  - re-enabling resets the trigger.
- **Zak:** `_on_trigger` disables a `once` trigger after its first enter, so no leave follows.
- **Scaling:** the codec keeps the zones, and the active curve switches inside a zone and back outside it.

### Rollout

1. `Engine.Trigger`, `Scene.enable_trigger` and `_on_trigger`, with their tests.
2. Port `MainStreet.gasOffTrigger` and `fireHydrantTrigger`, and check them in game.
3. Scaling triggers.

`WillieMeetTrigger` and the flashback triggers come later: they need content this repo doesn't have yet (`heardAbout`, Willie).

## Open decisions

- **Arming:** automatic, as in DeloresDev (recommended), or an explicit `add_trigger` in `enter`, as in TWP?
- **Scaling triggers:** part of this work, or a separate piece?
- **Re-enabling:** reset the trigger to "not inside" (proposed) or keep TWP's behavior?
