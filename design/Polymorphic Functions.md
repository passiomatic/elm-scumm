# Polymorphic Functions

How engine functions deal with the different kinds of things a script can pass them: characters, room objects, rooms, and plain points. This page covers what this engine does now, what DeloresDev and TWP do, and what's still open. It's a working design log, like the other `design/` docs.

**Sources:**
- DeloresDev's API docs in the local checkout: `~/Projects/DeloresDev/HelpDocsHtml/{actor,object,room}_functions.html`, and its scripts in `~/Projects/DeloresDev/Scripts/`.
- TWP (`engines/twp` in ScummVM), fetched with `gh`: `squtil.cpp`, `resmanager.{h,cpp}`, `actorlib.cpp`, `objlib.cpp`. DeloresDev's own engine source isn't public, so TWP is the nearest real implementation of how the natives resolve their arguments.

## Current status

**One type, one namespace, no kind checks.**
- Characters and room objects are the same Elm `Actor` record, kept in one `model.actors` dict.
- Scripts reach both through the `Actor.*` namespace.
- Every native finds its subject with `Engine.actorId`, which accepts any table with a numeric `_id` (`src/Engine.elm`).

That leaves two holes:
- **An object passed where a character is expected goes through.** `Actor.walk_to(Diner.radio, …)` and `Actor.select(Diner.radio)` are queued like any other call.
- **So does a room.** Rooms carry `_id` too (1..N), and `Engine.sceneId` reads the same field. The effect then names an id no actor has, and `Main.updateActor` (a `Dict.update`) drops it silently.

**The id ranges** (characters from `Engine.firstCharacterId` = 1000, objects from `Engine.firstObjectId` = 3000) **are read in one place only:** `Main.resolveCostumeAssets`. An object draws its animations from its room's JSON, and a character draws its costume. Id allocation is the only other code that knows the ranges: `_create_actor` for characters, `Actor.objectActors` for objects.

**Game code does call `Actor.*` on objects:**
- `set_state` / `state`: doors (`Delores/SystemHelpers.zak`), the Diner radio, the Alleyway neon;
- `set_interactive`: MainStreet's `bankDoor`;
- `use_position`: the click-walk code, whose target can be of either kind.

**Two functions take a polymorphic target so far:**

| Function | Accepts |
|---|---|
| `Actor.walk_to(actor, target[, dir])` | a `{x, y}` point (with an optional direction), an object or spot (its use position), or a character (stopping just short of it) |
| `Actor.place_at(actor, room, target)` | a `{x, y}` point, or an object, spot or character (its use position, facing its use direction; a scene object must belong to `room`) |
| `Actor.face(actor, dir)` | a direction string only |
| `Scene.enter_from(door)` | a door only |
| `Scene.enable_trigger(trigger, on)` | a trigger object only |

`place_at` always takes the room. DeloresDev's `actorAt(actor, spot)` form, which takes the room from the spot, isn't ported: of its 7 uses, two quietly move the actor to another room (`SheriffsOffice.dinky:227`, `Ending.dinky:95`), which the call doesn't show.

Scripts also have no way to ask what kind a table is (no `is_actor`).

## How DeloresDev does it

**The kind is in the function name.** DeloresDev has two families, many of them in matching pairs:

| Actor | Object |
|---|---|
| `actorWalkTo`, `actorFace`, `actorTurnTo`, `isActorWalking`, `isActorTalking`, `isActorInRoom`, `sayLine` | `objectState`, `objectTouchable`, `objectHidden`, `objectUseDir` |
| `actorAlpha`, `actorScale`, `actorOffset`, `actorUsePos`, `actorHotspot`, `actorUseLighting` | `objectAlpha`, `objectScale`, `objectOffset`, `objectUsePos`, `objectHotspot`, `objectUseLighting` |

`playAnimation(actor|object, …)` appears on both pages, and the `*UseLighting` pair is documented as taking "actor|object".

**The arguments a function acts on can be of several kinds:**
- `actorWalkTo(actor, pos|object|actor[, dir])`
- `actorFace(actor, pos|dir|object|actor)`, and `actorTurnTo` the same
- `actorAt(actor, [room,] pos|object|actor)`
- `objectPosition(object, point|object|actor)`
- `enterRoom(room|object[, door])`: an object stands for the room it's defined in
- `findRoom(name|id|room)`

**Asking about the kind:**
- `isActor(actor|object)`. It's used once in the scripts: `Inventory.dinky:114` picks "them" or "that" for an already-taken photo.
- `findActorAt`, `findObjectAt` and `findActorObjectAt`. In `findActorObjectAt`, actors take priority over objects.

## How TWP implements it

- **One C++ `Object` class serves both kinds.** Characters and objects all live in `_allObjects[id]` (`actorlib.cpp`'s `createActor` registers characters there too).
- **Two lookups do the kind checking** (`squtil.cpp:278-306`):
  - `sqobj` finds anything by id;
  - `sqactor` only searches the `_actors` list.

  `actor*` natives resolve their subject with `sqactor`, so an object passed to one throws "failed to get actor". `object*` natives use `sqobj`, so they accept a character too (`objectState`, `objectAt`, `objectTouchable`, `objectHidden`).
- **A mixed argument is sorted out by trying lookups or checking its type, not by id range:**
  - 3-argument `actorAt` tries `sqobj` (a spot), and falls back to `sqroom`;
  - `actorFace` checks whether the argument is an integer (a direction) before looking up an actor;
  - `actorWalkTo` resolves its target with `sqobj`.
- **Range checks exist but are rarely used.** `ResManager::isActor/isObject/isRoom` (`resmanager.cpp:125-134`) back `isObject` and `removeInventory`, which clears a character's inventory or removes an object from its owner (`objlib.cpp:1006`). `is_actor` is simply `sqactor(...) != nullptr`.
- **Id ranges** (`resmanager.h:37-42`): characters 1000–1999, rooms 2000–2999, objects 3000–99999, all in one id space. Ours differ on purpose: rooms have their own 1..N namespace, and characters run 1000–2999 (see `Engine.elm`).

## Side by side

| Concern | DeloresDev / TWP | This engine |
|---|---|---|
| Which kind a function is for | name prefix (`actor*` / `object*`) | one `Actor.*` namespace |
| Wrong kind passed | `actor*` rejects an object | accepted; a room id is dropped silently |
| Target can be several kinds | point / object / actor / direction / room | point / object / actor for `walk_to` and `place_at`; direction only for `face` |
| Kind check from scripts | `isActor` | none |
| How the engine tells kinds apart | lookup (`sqobj` / `sqactor`), sometimes ranges | ranges (`Engine.isCharacter` / `isObject`), read in one place |

## Proposal (not decided)

The id ranges make the first two steps cheap, and they fit a single `Actor.*` namespace better than DeloresDev's name prefixes would: the kind comes from the id, not the function name.

1. **Reject the wrong kind at the boundary**, as `sqactor` does.
   - A `Engine.characterId` would wrap `Engine.isCharacter`, and the character-only natives would use it: `walk_to`, `face`, `walk_forward`, `stop_walking`, `say_line`, `select`, `set_costume`, `use_walkbox_set`, `place_at`.
   - The natives meant for either kind keep `Engine.actorId`: `set_state` / `state`, `play_animation`, `set_interactive` / `is_interactive`, `set_visible`, `use_position`, `hide_layer` / `show_layer`, `set_hotspot`, `set_offset`, `is_animating`.
   - This also closes the room-as-actor hole, since room ids 1..N fall in neither range.
2. **One target decoder for `walk_to`, `face` and `place_at`:**
   - a table without `_id` is a point;
   - an object id means the object's use position and use direction;
   - a character id means the character's position.

   One definition of what a target means, instead of each native growing its own. Partly there: an object target's place is `Actor.usePlace` for both `walk_to` and `place_at`, but each native still decodes its own arguments.
3. **Leave `is_actor` for later.** Its only real use is the photo system, which isn't ported.
