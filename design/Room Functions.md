# Room functions: DeloresDev's real API, ranked by actual use

Same exercise as `design/Actor Functions.md`, one page over: DeloresDev's room API, ranked by use in the shipped game, side by side with the Zak function that ported it. Zak says "scene" for a room, so the functions live in `Scene`.

## Source and method

The catalog is DeloresDev's own `room_functions.html`. Usage counts are over the 45 `.dinky` files under `DeloresDev/Scripts`, matching each function name immediately followed by `(`, with `/* ... */` and `//` comments stripped first.

## Table

| Dinky function | Zak function | Description | Dinky uses |
|---|---|---|---|
| `defineRoom(table)` | `Scene.define`, through the game's `define_scene` | Defines a room using `table` as its code; adds `_id`/`_key` to it. | **24** |
| `roomLightEnable(id, state)` | `Scene.enable_light(scene, id)` / `Scene.disable_light(scene, id)`; `Scene.set_light_enabled(scene, id, enabled)` for a computed value | Enables or disables a room light. The scene is always named (`design/Lighting.md`). | 12 |
| `walkboxHidden(name, state)` | `Scene.enable_walkbox(scene, name)` / `Scene.disable_walkbox(scene, name)`; `Scene.set_walkbox_enabled(scene, name, enabled)` | Sets a walkbox's hidden state. The state is turned around, and a name the scene has no walkbox for logs a warning instead of returning DeloresDev's count, which no script reads. | 11 |
| `enableTrigger(trigger, state)` | `Scene.enable_trigger(trigger)` / `Scene.disable_trigger(trigger)`; `Scene.set_trigger_enabled(trigger, enabled)` | Turns a trigger on or off while the scene runs (`design/Triggers.md`). | 9 |
| `enterRoom(room[, door])` | `Scene.enter_from(door)` through a door, `Scene.show(scene)` for a close-up or a title card | Enters a new room. | 9 |
| `ambientLight([room,] color)` | `Scene.set_ambient_light(scene, color)` | Sets a room's ambient light. The scene is always named (`design/Lighting.md`). | 6 |
| `roomLayer(room, layer, state)` | `Scene.show_layer(scene, layer)` / `Scene.hide_layer(scene, layer)`; `Scene.set_layer_visible(scene, layer, visible)` | Shows or hides a room layer, by its number in the scene's file (`zOrder`). | 5 |
| `roomToScreen(point)` | — | Room coordinates to screen coordinates. | 4 |
| `findRoom(name\|id\|room)` | — | A room from its name, id, or table. | 3 |
| `roomSize(room)` | — | A room's size, from its image. | 3 |
| `screenToRoom(point)` | — | Screen coordinates to room coordinates. | 3 |
| `addTrigger(trigger, func)` | a `trigger_enter`/`trigger_leave` hook on the trigger | Registers a trigger. Only DeloresDev's own `_enterObject` calls it, for every object with trigger callbacks; the engine does that itself here (`Actor.crossTriggers` counts every trigger with a hook). | 1 |
| `findObjectAt(pos)` | — | The touchable object at a room point. | 1 |
| `findActorObjectAt(pos)` | — | The touchable actor or object at a room point, actors first, never the selected actor. | 1 |
| `clampInWalkbox(pos[, pos2])` | — | A point clamped inside the room's walkboxes. | 1 |
| `removeTrigger(object\|id)` | — | Removes a trigger from the room. | 0 |
| `findActorAt(pos)` | — | The touchable actor at a room point. | 0 |
| `roomLightPosition(id, pos\|object)` | — | Moves a room light. | 0 |

`currentRoom`, a global variable rather than a function, has **41 uses**. Its Zak function is `Scene.current()`.

## Why the rest isn't ported

- **Done by the engine in Elm:** `roomToScreen`, `screenToRoom` and `findActorObjectAt`. DeloresDev's scripts call them only for the hover text, the click and the drag of an item (`SystemHelpers.dinky:928-1040`, `UIHelpers.dinky:218`), which are the engine's job here (`guide/Input.md`).
- **Not needed in Zak:** `findRoom`, since every scene is a global table (`Diner`), and DeloresDev calls it only to start in a room by name (`Boot.dinky:181`) and from its debug helpers.
- **Needed by the specks of dust:** `roomSize`, `findObjectAt` and `clampInWalkbox`. Outside the debug helpers, only `DustHelpers.dinky` calls them. They're listed with the specks in `design/Unimplemented.md`.
- **Never called:** `removeTrigger`, `findActorAt` and `roomLightPosition`.
