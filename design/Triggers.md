# Triggers

Triggers are invisible zones in a room that run script code when the selected actor walks in or out of them. This doc covers how DeloresDev and TWP implement them, what Dinky scripts actually use, and a proposal for this engine. It's a working design log, like the other `design/` docs. Nothing in the proposal is implemented yet.

**Sources:**
- DeloresDev, local checkout `~/Projects/DeloresDev`:
  - docs: `HelpDocsHtml/room_functions.html` (`addTrigger`, `removeTrigger`, `enableTrigger`), `actor_functions.html` (`isActorInTrigger`), `gamesystem_callbacks.html` (`_enterObject`), `gamesystem_comands.html` (`_triggerCallback`);
  - scripts: `Scripts/Helpers/SystemHelpers.dinky`, `Scripts/Defines.dinky`, `Scripts/Rooms/*.dinky`, `Templates/TRIGGERNAME.dinky`;
  - data: `Wimpy/*.wimpy`.

  DeloresDev's engine source isn't public, so its side comes from the scripts, docs and data. Most of the HTML docs are one line of markup, so they're cited by file and entry, not line.
- TWP (`engines/twp` in ScummVM, master as of 2026-10-07), fetched with `gh`: `roomlib.cpp`, `twp.cpp`, `actorlib.cpp`, `object.{h,cpp}`, `room.{h,cpp}`.
- This engine: `src/Engine/Scene.elm`, `src/Engine/Actor.elm`, `src/Main.elm`, `Shared/SystemHelpers.zak`, `Delores/Scenes/*.json`.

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

**Phases 1 and 2 are implemented** (2026-10-07):
- **Phase 1:** arming, crossing detection, `Scene.enable_trigger` and `_on_trigger`.
- **Phase 2:** MainStreet's `fireHydrantTrigger` and `gasOffTrigger` (`Delores/Scenes/MainStreet.zak`), plus a minimal `fireHydrant` (name, look-at, `smell_count`). Checked in game:
  - leaving the gas zone westward from the Diner door fires `trigger_leave` once;
  - walking into the hydrant zone says the smell line once; re-entering fires `trigger_enter` again but says nothing, since `smell_count` is 1.

  The valve can't be cranked in game yet (it needs the screwdriver), so `gasOffTrigger`'s reset has nothing visible to undo for now.

- **Data:**
  - `scripts/convert_wimpy.py` writes trigger objects as `kind: "Trigger"`, with their hotspot (`Engine.Scene.ObjectKind`);
  - `Actor.sceneObject` (`src/Engine/Actor.elm`) turns them into actors of the `Trigger` kind, which keep their zone in their own `hotspot` and are never clicked;
  - `Scene.define` (`Engine.Natives.Scene`) gives each one a Zak table, when the script doesn't define it.
- **The trigger keeps its own state** (2026-11-05): it's an actor of the `Trigger` kind (`src/Engine/Actor.elm`), which knows whether it's enabled and whether the selected actor is inside it, TWP's `_triggerActive`. `Engine.Actor` has what's about one trigger: `setTriggerEnabled` switches it, `crossTrigger` tells whether the actor has just walked into or out of it, and `resetTrigger` puts her outside it, running no `trigger_leave`.
- **`Engine.Trigger`** (2026-11-06) has the rules of a scene's triggers:
  - `cross` tests the actor's feet against the scene's triggers that have a `trigger_enter` or `trigger_leave`, and reports the crossings (`Trigger.Crossing`: `Enter` or `Leave`, after the hooks they run);
  - `reset` puts the actor outside a scene's triggers;
  - `run` runs the trigger's own `trigger_enter`/`trigger_leave`.
- **`Engine.Game`** ties them to the scenes and the frame:
  - entering a scene puts the actor outside its triggers (`Engine.Trigger.reset`) before its `enter` runs;
  - `Game.runTriggers`, the frame step `Main` runs after the motors, crosses the selected actor's triggers and runs each crossing.
- **`Scene.disable_trigger(trigger)`**, **`Scene.enable_trigger(trigger)`** and **`Scene.set_trigger_enabled(trigger, enabled)`** (`src/Engine/Natives/Scene.elm`) switch the trigger itself, in any scene, so a disable outlasts the visit (see "Decisions"). Anything that isn't a trigger is a console warning.
- **No global in between (2026-10-23).** The engine calls the trigger's `trigger_enter(self, actor)` or `trigger_leave(self, actor)` itself, as a thread of the current scene, as TWP's `callTrigger` calls the trigger's closure (`twp.cpp:1969-2018`). The global `_on_trigger`, which Phase 1 added to port `_triggerCallback`, only passed the call on, and is gone (`design/Event API cleanup.md`, step 4). Its `once` went with it, as no ported trigger has one: a trigger that fires once calls `Scene.disable_trigger(self)` in its `trigger_enter`, as MainStreet's `WillieMeetTrigger` does, and stays off (see "Decisions").
- **Tests:** `tests/Test/Engine/Trigger.elm`.
- **Scaling zones are kept but unused:** `scalingCodec` (`src/Engine/Scene.elm`) reads them into `Scene.scalingTriggers`, so Scene Studio saves them back, and the game still scales with the base curve only (`design/Unimplemented.md`, "Scaling triggers").

## Proposal

### Zak side

Keep DeloresDev's content shape, in Zak's naming, with one difference: the table comes from `define_object`, not a plain table. `define_scene` stamps the object id (`_id`) only on a table with a `_key`, which `define_object` sets. A plain table would get no id, and would never reach its object:
```
gasOffTrigger = define_object("gasOffTrigger", {
    trigger_leave = function(self, actor):
        Alleyway.valve.position = "normal"
        return nil
    end
}),
```

- **Arming is automatic, as in DeloresDev.** Entering a room arms every `Trigger`-kind object whose table has `trigger_enter` or `trigger_leave`. There's no `add_trigger` native, because no content calls one.
- **New native `Scene.enable_trigger(trigger, on)`.** `false` becomes a `WorldChange` (`TriggerDisabled ActorId`). `true` is an error for now, because what re-enabling does is deferred (see "Decisions"): the proposal is to reset the trigger to "not inside", so it fires enter again if the actor is standing in it, which differs from TWP, where `enableTrigger` leaves `_triggerActive` alone.
- **New global `_on_trigger(trigger, actor, entered)`** in `Shared/SystemHelpers.zak`. The engine calls it the way it calls `Game.on_actor_arrived`. It ports `_triggerCallback`:
  - when the trigger has `once`, it calls `Scene.enable_trigger(trigger, false)`;
  - it runs `trigger_enter` or `trigger_leave` inside `Thread.start`. That makes it a local thread, as in TWP: the body can wait, and the thread is stopped on a room change.
- **Dropped,** because nothing ported or planned uses them: `any_actor`, `trigger_on`, the combined `trigger(actor, state)` form, `addTrigger`'s `code` argument, and `removeTrigger`.
- **`Actor.in_trigger(actor, trigger)`** (2026-10-19), DeloresDev's `isActorInTrigger`: whether the actor's feet are inside the trigger's hotspot, by the same test as the callbacks, but for any actor (the SheriffsOffice asks about the Sheriff) and any trigger, armed or not, as TWP's `actorInTrigger`. Unlike TWP, an actor in another scene is never in it. It reads both actors in the game (`Engine.Natives.Actor`).

### Elm side

- **New `Engine.Trigger` module, built around one type:**
  - `Triggers`: each armed trigger's id, mapped to whether the selected actor is inside it;
  - `arm : World -> Scene -> Dict ActorId Actor -> Triggers`: the triggers to arm on room entry;
  - `disable`;
  - a pure `update : Vec2 -> Dict ActorId Actor -> Triggers -> ( List Crossing, Triggers )`, where `Crossing` is `Entered ActorId` or `Left ActorId`.

  The containment test is `Rect.isPointInside (Actor.absHotspot trigger) feet`. `feet` is the selected actor's `absAnchor`, the same point `Actor.position` gives.
- **`Model.triggers`:**
  - re-armed in `SceneEnterFrom`, after the actors are placed and before the enter changes are applied, as DeloresDev arms them before `enter`: an `enter` that disables a trigger wins;
  - the old room's triggers are dropped without a leave, as in TWP.
- **New frame step `updateTriggers`:**
  - it goes right after `applyChanges`, so teleports from `place_at` count;
  - for each crossing it calls `callZak "_on_trigger"` (`Engine.callGlobal` after stamping live state);
  - the resulting changes are applied next frame, as with arrival.
- **Only the selected actor counts,** as in TWP and in DeloresDev's default.

### Scaling triggers (deferred)

Not part of the first implementation; tracked in `design/Unimplemented.md`. When it comes, it's built on the same containment test, with no Zak involved:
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
  - an actor who starts inside fires enter on the first update.
- **`Scene.enable_trigger`:** `false` queues `disable_trigger`; `true` and a non-object argument are errors.
- **Zak:**
  - `_on_trigger` runs `trigger_enter` with the trigger as `self`, and disables a `once` trigger first;
  - a missing callback does nothing;
  - the callback runs in a thread, so it can wait.
- **Scaling, once it's done:** the codec keeps the zones, and the active curve switches inside a zone and back outside it.

### Rollout

1. `Engine.Trigger`, `Scene.enable_trigger` and `_on_trigger`, with their tests.
2. Port `MainStreet.gasOffTrigger` and `fireHydrantTrigger`, and check them in game.
3. Later, as a separate piece: scaling triggers.

`WillieMeetTrigger` and the flashback triggers come later: they need content this repo doesn't have yet (`heardAbout`, Willie).

## Decisions

- **Arming is automatic** (2026-10-07), because DeloresDev's content relies on `_enterObject` arming its triggers. There's no `add_trigger` native.
- **Scaling triggers are deferred** (2026-10-07). They aren't part of the first implementation; the "Scaling triggers" section above stays as the plan for later.

- **A disabled trigger stays disabled** (2026-11-05) until a script enables it, across visits and saves, as a disabled walkbox does: the trigger keeps it itself (`Actor.Trigger`), and `Engine.SaveGame` saves it with the trigger. Both reference engines forget a disable on the next entry: TWP's `exitRoom` clears the room's triggers and its rooms add them again in `enter`, and DeloresDev's `_enterObject` arms every trigger on room entry. DeloresDev's `once` survived that only through a field of the trigger's, `trigger_on <- NO`, which `_enterObject` reads (`SystemHelpers.dinky:435-438`, `:1109-1111`). Here a trigger that fires once disables itself, as `WillieMeetTrigger` does, and stays off. The BookStore's ladders, the only other triggers scripts switch, set all of theirs in every `enter`, so they behave the same either way.
- **Re-enabling resets to "not inside"** (2026-10-27, deferred since 2026-10-07): `Scene.enable_trigger(trigger)` starts it with the actor outside, as entering a scene does, so an actor standing in it enters it on the next frame. TWP's `enableTrigger` keeps `_triggerActive` instead, but ours is forgotten by `disable`. The BookStore's ladders, the only ones to re-enable, never do it with Delores inside, so both behave the same there. Enabling an enabled trigger leaves its state alone.
