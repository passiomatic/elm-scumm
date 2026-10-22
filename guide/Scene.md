# Scene

A scene is one place in the game: its background art and layers, its walkboxes, its lights, and its objects. Its art and geometry come from the scene's data file; its behavior comes from the table given to `Scene.define`, which the `Scene` functions take wherever they need a scene (`Kitchen`). The scene's objects are fields of that same table (`Kitchen.backDoor`), and take the [`Actor`](Actor.md) functions.

Like the `Actor` functions, most functions here make a change and return `nil` right away: the change is made at once, and the function never waits for what follows from it. A screen effect plays on its own while the script carries on; wait out its duration with `Thread.wait_for` when the script should wait for it.

A **color** is a `"#rrggbb"` or `"#rrggbbaa"` string, the way an actor's `talk_color` is written. Passing the wrong kind of value is a runtime error.

## Scene.define(name, table)

Gives the scene named `name` its table, and gives `table` back. The scene itself, with its objects, comes from its data file and is in the game before any script runs; this gives it its script side:

- `table` gets the scene's id (`_id`), and `name` becomes a global;
- each object table among its fields (one with a `_key` naming an object of the scene) gets the object's id (`_id`) and the scene's (`_scene_id`); its `initial_state`, if any, is the state the object starts in;
- each object of the scene that `table` doesn't have gets a table of its own, so scripts still reach it (`Kitchen.stove`), and can't be clicked.

A scene with no data file, or an object the scene doesn't have, is warned about.

```
Scene.define("Kitchen", {
    radio = { _key = "radio", initial_state = "off" },
    enter = function(self, from_door):
        Actor.say_line(Cook, "Welcome back.")
        return nil
    end
})
```

A game usually wraps this in a helper of its own, as Delores's `define_scene` does with `define_object` for each object.

## Scene.enter_from(door)

Takes the player's actor (see `Actor.select`) into the scene `door` belongs to: the actor arrives at `door`'s use position, facing away from the door. It all happens before the line after this call runs: the sounds not started as global stop, the scene being left runs its `exit` hook, then the game's `_on_exit_scene(scene)` runs, if the game has one, and every thread the scene owns stops (see `Scene.start_thread`), those `exit` started included; then the new scene becomes the current one, the camera follows the actor, and the new scene's `enter` hook starts, then the game's `_on_enter_scene(scene)`, if the game has one: for what the game does on every scene change, as starting the scene's music. `exit` and `_on_exit_scene` can't wait: it stops at its first wait, without an error (a known issue). An error in any of them is logged, and the scene change goes on.

An error if no actor has been selected yet, or if `door` is in no scene. The game has to enter its first scene this way before the boot script first waits or returns.

The thread that calls `enter_from` keeps running; if it's one of the scene's own threads, it stops at its next wait. On the line after the call, `Scene.current()` is the new scene, and `Scene.start_thread` starts threads the new scene owns.

```
Scene.enter_from(Lobby.kitchenDoor)
```

## Scene.current()

The scene the player is in, as the table given to `Scene.define`. In a scene's `enter` hook, it's that scene already. Only meaningful once the game has entered its first scene.

```
if Scene.current() == Kitchen:
    Actor.say_line(Cook, "Out of my kitchen!")
end
```

## Scene.start_thread(closure)

Starts `closure` as a thread that belongs to the current scene, and gives back its id, as `Thread.start` does. Leaving the scene stops it; nothing else does, short of `Thread.stop` or `closure` returning. An error if there's no current scene yet.

A thread started with `Thread.start` belongs to whatever started it instead. Inside a scene's `enter` hook, that's the scene already; inside a verb, it's the player's action, which a later click can cut short. Use `Scene.start_thread` for something a verb starts that should keep going for as long as the player stays in the scene.

Right after `Scene.enter_from`, the current scene is still the one being left, so a thread started then stops with it.

```
verb_use = function(self):
    Actor.set_state(self, "on")
    self.hum_thread = Scene.start_thread(function():
        while true:
            Actor.play_animation(Kitchen.fridge, "shake")
            Thread.wait_for(Random.number(4, 8))
        end
    end)
    return nil
end
```

## Scene.transition(effect, time)

Plays a whole-screen effect over `time` seconds:

- `"fade_out"` covers the screen with black, and `"fade_in"` reveals it again;
- `"blinds_down"` closes a set of blinds over the screen, and `"blinds_up"` opens them again.

Entering a scene is an instant cut: pair the effects with `Scene.enter_from` for a transition, waiting out each one.

```
Scene.transition("fade_out", 0.5)
Thread.wait_for(0.5)
Scene.enter_from(Street.lobbyDoor)
Scene.transition("fade_in", 0.5)
```

## Scene.flash(color, time)

Fills the screen with `color`, fading back to the scene over `time` seconds. `time` must be more than 0.

```
Scene.flash("#ffffff", 0.25)   # a camera flash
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

Hides one of `scene`'s layers, by its number in the scene's data file.

```
Scene.hide_layer(Cellar, -1)
```

## Scene.set_layer_visible(scene, layer, visible)

Shows or hides one of `scene`'s layers, by its number in the scene's data file.

```
Scene.set_layer_visible(Cellar, -1, lamp_on)
```

## Scene.show_walkbox(scene, name)

Turns on `scene`'s walkbox called `name`, so actors can walk into it again. A name the scene has no walkbox for changes nothing, with a warning in the browser console.

```
Scene.show_walkbox(Jail, "cell_door")   # the cell door is open
```

## Scene.hide_walkbox(scene, name)

Turns off `scene`'s walkbox called `name`. No actor can walk into a hidden walkbox, nor reach the walkboxes that only connect through it.

```
Scene.hide_walkbox(Jail, "cell_door")   # the cell door is shut
```

## Scene.set_walkbox_visible(scene, name, visible)

Turns `scene`'s walkbox called `name` on or off.

```
Scene.set_walkbox_visible(Jail, "cell_door", door_open)
```

## Scene.disable_trigger(trigger)

Turns `trigger` off: it stops reacting to actors walking in and out of it until the scene is entered again.

```
Scene.disable_trigger(Lobby.doormat)
```
