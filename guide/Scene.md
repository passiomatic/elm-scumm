# Scene

A scene is one place in the game: its background art and layers, its walkboxes, its lights, and its objects. Its art and geometry come from the scene's data file; its behavior comes from the table given to `Scene.define`, which the `Scene` functions take wherever they need a scene (`Kitchen`). The scene's objects are fields of that same table (`Kitchen.backDoor`), and take the [`Actor`](ActorReference.md) functions.

Like the `Actor` functions, most functions here make a change and return `nil` right away: the change is made at once, and the function never waits for what follows from it. A screen effect plays on its own while the script carries on; wait out its duration with `Thread.wait_for` when the script should wait for it.

A **color** is a `"#rrggbb"` or `"#rrggbbaa"` string, the way an actor's `talk_color` is written. Passing the wrong kind of value is a runtime error.

## Scene.define(name, table)

Gives the scene named `name` its table, and gives `table` back. The scene itself, with its objects, comes from its data file and is in the game before any script runs; this gives it its script side:

- `table` gets the scene's id (`_id`) and its name (`_key`), and `name` becomes a global;
- each object table among its fields (one with a `_key` naming an object of the scene) gets the object's id (`_id`) and the scene's (`_scene_id`); its `initial_state`, if any, is the state the object starts in;
- each object of the scene that `table` doesn't have gets a table of its own, so scripts still reach it (`Kitchen.stove`), and can't be clicked.

A scene with no data file, or an object the scene doesn't have, is warned about.

```
Scene.define("Kitchen", {
    radio = { _key = "radio", initial_state = "off" },
    enter = fn(self, from_door):
        Actor.say_line(Cook, "Welcome back.")
    end
})
```

A game usually wraps this in a helper of its own, as Delores's `define_scene` does with `define_object` for each object.

## Scene.enter_from(door)

Takes the player's actor (see `Actor.select`) into the scene `door` belongs to: the actor arrives at `door`'s use position, facing away from the door. It all happens before the line after this call runs: the sounds not started as global stop, the scene being left runs its `exit` hook, then the game's `Game.on_exited_scene(scene)` runs, if the game set one, and every thread the scene owns stops (see `Scene.start_thread`), those `exit` started included; then the new scene becomes the current one, the camera follows the actor, and the new scene's `enter` hook starts, then the game's `Game.on_entered_scene(scene)`, if the game set one, then `Game.on_actor_entered(actor)` for each character in the scene (see [Game](Game.md)). `exit` and `Game.on_exited_scene` can't wait: it stops at its first wait, without an error (a known issue). An error in any of them is logged, and the scene change goes on.

An error if no actor has been selected yet, or if `door` is in no scene or has no use position (a prop or a trigger). The game has to enter its first scene this way, or with `Scene.show`, before the boot script first waits or returns.

The thread that calls `enter_from` keeps running; if it's one of the scene's own threads, it stops at its next wait. On the line after the call, `Scene.current()` is the new scene, and `Scene.start_thread` starts threads the new scene owns.

```
Scene.enter_from(Lobby.kitchenDoor)
```

## Scene.show(scene)

Puts `scene` on screen without moving anyone, for a scene nobody walks into, such as title cards or a close-up, and to come back from one. It's the same scene change as `Scene.enter_from`, `exit` and `enter` hooks included, but nobody arrives: `enter` gets `nil` for its door. A screen `Scene.fade_out` or `Scene.blinds_down` covered stays covered across it.

Where the camera goes depends on the player's actor (see `Actor.select`):

- if she's in `scene`, the camera starts on her and follows her, as after `Scene.enter_from`;
- if not, it sits at the scene's center, following nobody. She stays in her own scene, out of sight, and the player's input is off (see `Game.is_input_off`) until she's in the scene on screen again: back through `Scene.show` of her scene, or through `Scene.enter_from`.

A **close-up** is a scene the player only looks at, such as a letter or a map, put on screen with `Scene.show`: one with `"closeUp": true` in its data file. Pressing ESC on it, or clicking the back button at the top left of the screen, shows the player's actor's own scene again, unless a cutscene, a conversation or a `Thread.with_input_off` block is running. The button shows only while it would work. Its art and colors are the game's, in the `[ui]` table of its `Settings.toml`: the `back_button_frame` of its `sheet`, tinted with `back_button_color`, and `back_button_hover_color` under the mouse.

An error if `scene` isn't a scene the game has.

```
Scene.fade_out()
Scene.show(TitleCards)
Scene.fade_in(1)
```

```
Actor.place(Hero, Street, Street.startSpot)
Scene.show(Street)   # the camera starts on her
```

## Scene.current()

Returns the scene the player is in, as the table given to `Scene.define`, or `nil` for a scene no script defined. In a scene's `enter` hook, it's that scene already. An error before the game has entered its first scene.

```
if Scene.current() == Kitchen:
    Actor.say_line(Cook, "Out of my kitchen!")
end
```

## Scene.size(scene)

Returns the whole scene's size in pixels, as `{ x, y }`: `x` is its width and `y` its height, the part off screen included. The table is new each time, so changing it doesn't change the scene.

```
let size = Scene.size(Scene.current())
let spot = { x = Random.number(0, size.x), y = size.y - 20 }
```

## Scene.create_object(table, sheet, frame)

Makes `table` a new object in the current scene, drawn with the frame `frame` of the sprite sheet `sheet`, and gives `table` back. The table gets an id (`_id`), a name (`_key`: its own if it has one, else the frame's) and its scene's id (`_scene_id`), as a scene's objects have. The object can be clicked, and is drawn in front of the scene's objects, but it stands at `{ x = 0, y = 0 }` with no hotspot and no use position until the script places it and gives it those.

It's gone when the scene is left, and a saved game doesn't keep it: to have it there every time, make it again when the scene is entered.

```
let crumb = Scene.create_object({
    name = "crumb",
    verb_look_at = fn(self):
        Actor.say_line(Hero, "Someone had toast.")
    end
}, "Kitchen", "crumb")
Actor.place(crumb, Kitchen, { x = 120, y = 150 })
Actor.set_hotspot(crumb, { x = -4, y = -4 }, { x = 4, y = 4 })
```

A table that already belongs to an actor is a runtime error. The sheet and frame aren't checked: a wrong one draws nothing.

## Scene.actor_at(point)

Returns the actor at `point` in the current scene, a `{ x, y }` position: the one whose hotspot holds it, the front one if several do, as the cursor would point at it. `nil` if there's none. Hidden and non-interactive actors don't count, and neither does the actor the player is using (see `Actor.select`).

```
let size = Scene.size(Scene.current())
let spot = { x = Random.number(0, size.x), y = size.y - 20 }
if Scene.actor_at(spot) == nil:
    Actor.place(crumb, Scene.current(), spot)
end
```

A value that isn't a position is a runtime error.

## Scene.start_thread(closure)

Starts `closure` as a thread that belongs to the current scene, and gives back its id, as `Thread.start` does. Leaving the scene stops it; nothing else does, short of `Thread.stop` or `closure` returning. An error if there's no current scene yet.

A thread started with `Thread.start` belongs to whatever started it instead. Inside a scene's `enter` hook, that's the scene already; inside a verb, it's the player's action, which a later click can cut short. Use `Scene.start_thread` for something a verb starts that should keep going for as long as the player stays in the scene.

Right after `Scene.enter_from`, the current scene is already the new one, so a thread started then belongs to the scene just entered.

```
verb_use = fn(self):
    Actor.set_state(self, "on")
    self.hum_thread = Scene.start_thread(fn():
        while true:
            Actor.play_animation(Kitchen.fridge, "shake")
            Thread.wait_for(Random.number(4, 8))
        end
    end)
end
```

## Scene.fade_out([time])

Covers the screen with black over `time` seconds, or at once with no `time`. The screen stays covered, through scene changes too, until `Scene.fade_in` or `Scene.blinds_up` reveals it. Covering or revealing replaces the one under way, from where it had got to. A negative time is an error.

Entering a scene is an instant cut: pair the fades with `Scene.enter_from` for a transition. The script waits out each one itself.

```
Scene.fade_out(0.5)
Thread.wait_for(0.5)
Scene.enter_from(Street.lobbyDoor)
Scene.fade_in(0.5)
```

To start a scene on a black screen, cover it at once and fade in later:

```
Scene.fade_out()
Scene.enter_from(Street.lobbyDoor)
Thread.wait_for(1)
Scene.fade_in(2)
```

## Scene.fade_in([time])

Reveals a covered screen over `time` seconds, or at once with no `time`. It starts from however much is covered, so on a clear screen it does nothing, and it reveals what `Scene.blinds_down` covered too. A negative time is an error.

```
Scene.fade_in(2)
```

## Scene.blinds_down([time])

Closes a set of black blinds over the screen, over `time` seconds, or at once with no `time`. Like `Scene.fade_out`, the screen stays covered until it's revealed.

```
Scene.blinds_down(0.4)
Thread.wait_for(0.4)
Actor.select(Bernard)
Scene.blinds_up(0.4)
```

## Scene.blinds_up([time])

Opens the blinds again, over `time` seconds, or at once with no `time`. Like `Scene.fade_in`, it starts from however much is covered, and reveals what a fade covered too.

```
Scene.blinds_up(0.4)
```

## Scene.flash(color, time)

Fills the screen with `color`, fading back to the scene over `time` seconds. `time` must be more than 0. It replaces a cover still on screen (see `Scene.fade_out`), so flash only a screen that isn't covered.

```
Scene.flash("#ffffff", 0.25)   # a camera flash
```

## Scene.draw_text(at, text, options)

Draws `text` over the scene on screen, until the player leaves it. `at` is an actor or an object, where it is when called, or a `{ x, y }` point. The text hangs from it by its top left corner, its top center or its top right corner, as `align` says.

`text` keeps its line breaks (`\n`), tabs (`\t`) and spaces, and can color part of itself with `#{rrggbb}`, up to `#{}`. A `#{` left unclosed, or a color that isn't six hex digits, is a runtime error.

`options` sets the look, in scene pixels:

- `font`: a font family, required: one the game declares in its `Fonts/fonts.css` (see [Fonts](Fonts.md)), or one every browser has;
- `size`: the font size, required;
- `color`: a `"#rrggbb"` color, black by default;
- `align`: `"left"` (the default), `"center"` or `"right"`;
- `width`: where lines wrap; with none, they don't;
- `rotation`: in degrees, negative counter-clockwise, 0 by default.

```
Scene.draw_text({ x = 145, y = 70 }, "Photos to take:\n#{008000}  • The editor. ✓#{}", {
    font = "Savior1", size = 24, width = 400, rotation = -3.5
})
Scene.draw_text(self.textSpot, headline, { font = "SpecialElite", size = 24, align = "center", width = 364 })
```

## Scene.set_ambient_light(scene, color)

Sets `scene`'s ambient light: the color its lit actors are tinted with wherever none of the scene's lights reach them. Works on any scene, not only the current one.

```
Scene.set_ambient_light(Cellar, "#40405aff")   # the power went out
```

## Scene.enable_light(scene, id)

Turns on the light numbered `id` in `scene`'s data file. An `id` the scene has no light for changes nothing.

```
Scene.enable_light(Scene.current(), 0)
```

## Scene.disable_light(scene, id)

Turns off the light numbered `id` in `scene`'s data file. A light that's off doesn't tint anything.

```
Scene.disable_light(Scene.current(), 0)
```

## Scene.set_light_enabled(scene, id, enabled)

Turns the light numbered `id` in `scene`'s data file on or off.

```
Scene.set_light_enabled(Scene.current(), 0, power_on)
```

## Scene.show_layer(scene, layer)

Shows one of `scene`'s layers, by its number in the scene's data file (the one that orders the layers). A number the scene has no layer for changes nothing, with a warning in the browser console.

```
Scene.show_layer(Cellar, -1)
```

## Scene.hide_layer(scene, layer)

Hides one of `scene`'s layers, by its number in the scene's data file. The objects the data file puts on that layer are hidden with it, and can't be clicked until it's shown again.

```
Scene.hide_layer(Cellar, -1)
```

## Scene.set_layer_visible(scene, layer, visible)

Shows or hides one of `scene`'s layers, by its number in the scene's data file.

```
Scene.set_layer_visible(Cellar, -1, lamp_on)
```

## Scene.enable_walkbox(scene, name)

Turns on `scene`'s walkbox called `name`, so actors can walk into it again. A name the scene has no walkbox for changes nothing, with a warning in the browser console.

```
Scene.enable_walkbox(Jail, "cell_door")   # the cell door is open
```

## Scene.disable_walkbox(scene, name)

Turns off `scene`'s walkbox called `name`. No actor can walk into a disabled walkbox, nor reach the walkboxes that only connect through it.

```
Scene.disable_walkbox(Jail, "cell_door")   # the cell door is shut
```

## Scene.set_walkbox_enabled(scene, name, enabled)

Turns `scene`'s walkbox called `name` on or off.

```
Scene.set_walkbox_enabled(Jail, "cell_door", door_open)
```

## Triggers

A trigger is an invisible area of a scene that reacts when the player's actor walks into it or out of it. It's an object the scene's data file marks as a trigger, with its area as its hotspot. Give its table one or both of these:

- `trigger_enter(self, actor)`: the actor has just walked in;
- `trigger_leave(self, actor)`: the actor has just walked out.

`self` is the trigger, and `actor` the one who crossed it. Only the player's actor (see `Actor.select`) sets triggers off. Each one runs as a thread the scene owns, so it can wait, and it stops when the scene is left.

A trigger with neither hook is just an area (see `Actor.in_trigger`). Whenever its scene is entered, every trigger that's on starts with the actor outside it: an actor who arrives standing in one walks into it on the next frame.

```
Scene.define("Lobby", {
    doormat = {
        _key = "doormat",
        trigger_enter = fn(self, actor):
            Scene.disable_trigger(self)
            Actor.say_line(actor, "Something squeaked.")
        end
    }
})
```

## Scene.disable_trigger(trigger)

Turns `trigger` off: it stops reacting to actors walking in and out of it until it's turned on again, however often its scene is left and entered, and a saved game keeps it off. A trigger that should go off only once disables itself at the start of its `trigger_enter`. An object that isn't a trigger changes nothing, with a warning in the browser console.

```
Scene.disable_trigger(Lobby.doormat)
```

## Scene.enable_trigger(trigger)

Turns `trigger` back on, counting the player's actor as outside it: if she's standing in it, its `trigger_enter` runs on the next frame. A trigger that's already on is left as it is. A trigger of another scene is on when that scene is entered.

```
Scene.disable_trigger(Library.ladderLeft)
Scene.enable_trigger(Library.ladderRight)
```

## Scene.set_trigger_enabled(trigger, enabled)

`Scene.enable_trigger` or `Scene.disable_trigger`, picked by `enabled`.
