# Defining and using scenes

A scene is one place in the game: its background art and layers, its walkboxes, its lights, and its objects. Its art and geometry come from the scene's data file; its behavior comes from the table given to `Scene.define`, which the `Scene` functions take wherever they need a scene (`Kitchen`). The scene's objects are fields of that same table (`Kitchen.backDoor`), and take the [`Actor`](ActorReference.md) functions. The [Scene function reference](SceneReference.md) lists every `Scene` function.

## The data file and the script

A scene has two halves. What it looks like and where things are is data, in `Scenes/<Name>.json`: its background and the other layers of its picture, cut from the sprite sheet it names; its size; its pixel scale, how many screen pixels each of its pixels takes; its walkboxes, its lights, its objects, and its scale curve. The data file is edited with SceneStudio, and like every file of the game it's only loaded once `make manifest` has listed it.

What the scene does is script: the Zak table the game gives to `Scene.define`, with the scene's hooks, `enter` and `exit`, and a table for each object the player can do something with. The two meet by name: the table named `"Kitchen"` is the script side of `Scenes/Kitchen.json`, and an object table's `_key` names one of the objects in the file.

The scene's objects all come from the data file, whatever their kind, with their position, their hotspot, their use position, their draw order and their animations. They're in the game before any script runs, so a script reaches them as fields of the scene's table (`Kitchen.stove`), and they take the [`Actor`](ActorReference.md) functions.

## Defining a scene

`Scene.define` gives a scene its table. The scene's name becomes a global, so scripts reach it everywhere, and each object table among its fields is joined to its object, starting in its `initial_state` if it has one:

```
Scene.define("Kitchen", {
    stove = {
        _key = "stove",
        initial_state = "off",
        verb_look_at = fn(self):
            Actor.say_line(Actor.current(), "It's cold.")
        end
    },
    enter = fn(self, from_door):
        Actor.say_line(Cook, "Welcome back.")
    end
})
```

An object the table leaves out still gets a table of its own, so scripts can reach it, but the player can't click it: a lamp that's only scenery. A name in the table that the scene's file doesn't have is warned about in the browser console.

Every scene table ends up with the same few things, so a game usually wraps `Scene.define` in a helper of its own. Delores's port has `define_scene` and `define_object`, which fill in each object's `_key` and give its doors and drawers their standard behavior.

## Entering and leaving

The player's actor goes from scene to scene through doors. `Scene.enter_from` takes it through a door, any object or spot with a use position, into the door's scene: it arrives at the door's use position, facing away from the door. The scene change happens all at once, before the line after the call runs. The scene being left runs its `exit` hook, then the game's `Game.on_exited_scene`; then the new scene becomes the current one, the camera picks up the player's actor, and the new scene's `enter` hook runs, given the door the actor came through, then `Game.on_entered_scene`, then `Game.on_actor_entered` for each character in it. `Scene.current` returns the scene the player is in from then on, `enter` included.

```
leave = fn(self):
    Scene.enter_from(Street.diner_door)
end
```

Leaving a scene ends what belonged to it: the threads it owns (see [Scene threads](#scene-threads)), the objects made in it while playing (see [Objects made while playing](#objects-made-while-playing)), and the texts drawn over it. Its characters stay where they are, and so does every change made to its objects. An `exit` hook can't wait: it stops at its first wait.

The game starts in no scene at all. Its boot script enters the first one, with `Scene.enter_from` or `Scene.show`, before it first waits or returns; a game that never enters one doesn't start.

## Scenes nobody walks into

Some scenes are only looked at: a title card, a letter, a map pinned to a wall. `Scene.show` puts a scene on screen without moving anyone. It's the same scene change as `Scene.enter_from`, hooks included, but nobody arrives, so `enter` gets no door. If the player's actor is in the scene shown, the camera follows it as usual; if not, the camera sits at the scene's center, the player's actor waits in its own scene, and the player's input stays off until it's back in the scene on screen.

```
Scene.show(Letter)
```

A close-up is such a scene with `"closeUp": true` in its data file. The player leaves it with ESC, or with the back button at the top left of the screen, which shows the player's actor's own scene again. The button shows only while leaving works: not during a cutscene, a conversation or a `Thread.with_input_off` block. A script can also leave a close-up itself, with `Scene.show` of the scene to go back to.

## Layers, the camera and depth

A scene's picture is its background plus any number of layers, each a frame of the scene's sprite sheet. Each layer has a number, its place among the others: the background is 0, the layers in front of it have negative numbers and the ones behind it positive ones. Each also has its own scroll speed: as the camera moves, a sky behind the scene scrolls slower than the background, and a lamp post in the foreground faster, which gives the scene its depth. An object the data file puts on a layer scrolls with it.

The camera shows as much of the scene as fits on screen at its pixel scale, and scrolls within the scene's size, never past its edges. It follows the player's actor, easing toward it as the actor walks. A script can hide a layer, and show it again (`Scene.hide_layer`, `Scene.show_layer`): the objects on a hidden layer are hidden with it, and can't be clicked.

Characters also get smaller as they walk away. The scene's scale curve gives the size a character is drawn at for how low its feet are, as points such as `"1.3@166"`, 1.3 times its size with its feet 166 pixels down the scene. Between two points the size changes gradually; above the first and below the last, it stays at theirs. Objects are always drawn at their own size. Which of two things is drawn in front is in [Drawing order](Actor.md#drawing-order).

## Walkboxes

The walkboxes are the scene's floor: the areas, drawn in its data file, that characters can walk on. How a walk follows them is in [Walking](Actor.md#walking).

A walkbox with a name can be turned off and on again, for a floor that changes while playing: a door that opens onto the rest of a room, a hole someone falls into. No character can walk into a walkbox that's off, nor reach the floor that only connects through it.

```
Scene.disable_walkbox(Jail, "cell_door")   # the cell door shuts
Scene.enable_walkbox(Jail, "cell_door")    # and opens again
```

## Lights

A scene's lights tint its characters: someone walking under a yellow lamp turns warmer as they pass. The picture itself isn't lit, since its art is already painted with the scene's light, and neither are objects.

A character is tinted with the scene's ambient color, except where it stands in one of the scene's lights. Each light, in the data file, has a number, a position, a color, and two radii: inside the inner one the light's color replaces the ambient color, and toward the outer one it fades back into it. A light can also flicker, like a fire, or reach only part of the floor.

A script can switch lights by their number (`Scene.enable_light`, `Scene.disable_light`) and change the ambient color (`Scene.set_ambient_light`), in any scene, not only the one on screen:

```
Scene.disable_light(Cellar, 0)
Scene.set_ambient_light(Cellar, "#40405aff")   # the power went out
```

## Triggers

A trigger is an invisible area of a scene that reacts when the player's actor walks into it or out of it: a doormat that squeaks, a street corner where the music changes. It's an object the scene's data file marks as a trigger, with its area as its hotspot. Its table gets `trigger_enter(self, actor)`, run when the player's actor has just walked in, `trigger_leave(self, actor)`, run when it has just walked out, or both. `self` is the trigger, and `actor` the one who crossed it. Only the player's actor sets triggers off. Each hook runs as a thread the scene owns, so it can wait, and it stops when the player leaves the scene.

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

A trigger can be turned off and on again (`Scene.disable_trigger`, `Scene.enable_trigger`). One that's off ignores the player's actor until it's turned back on, however often its scene is left and entered, and a saved game keeps it off. A trigger meant to go off only once turns itself off first thing, as the doormat above does.

Whenever its scene is entered, every trigger that's on starts with the player's actor outside it, so an actor who arrives standing in one walks into it on the next frame. A trigger with neither hook is just an area, which a script can ask about with `Actor.in_trigger`.

## Scene threads

A thread belongs to something, and stops when that ends. A thread a scene's `enter` hook starts belongs to the scene, and so does any thread started with `Scene.start_thread`: it stops when the player leaves the scene, which suits anything that only makes sense on screen, like a fridge that rattles every few seconds.

A thread started with `Thread.start` belongs to whatever started it. Inside a verb, that's the player's action, which the player's next click cuts short. A verb that starts something meant to last for as long as the player stays in the scene uses `Scene.start_thread` instead:

```
verb_use = fn(self):
    Actor.set_state(self, "on")
    Scene.start_thread(fn():
        while true:
            Actor.play_animation(Kitchen.fridge, "shake")
            Thread.wait_for(Random.number(4, 8))
        end
    end)
end
```

Since leaving a scene stops its threads and entering it runs `enter` again, `enter` is where a scene starts what runs while the player is there.

## Objects made while playing

Most objects come from the scene's data file. `Scene.create_object` makes one more in the current scene, while playing: a crumb on the floor, a coin that rolled out of a machine. The new object is drawn with a frame of a sprite sheet, in front of the scene's own objects, and can be clicked, but it starts at the scene's top left corner, with no hotspot and no use position: the script places it and gives it those.

```
let crumb = Scene.create_object({ name = "crumb" }, "Kitchen", "crumb")
Actor.place(crumb, Kitchen, { x = 120, y = 150 })
Actor.set_hotspot(crumb, { x = -4, y = -4 }, { x = 4, y = 4 })
```

An object made this way is gone when the player leaves the scene, and a saved game doesn't keep it. One that should be there every time is made again whenever the scene is entered, in its `enter` hook.

## Screen effects

A scene change is an instant cut. For a transition, a script covers the screen before it and reveals it after: with a fade to black (`Scene.fade_out`, `Scene.fade_in`) or a set of closing blinds (`Scene.blinds_down`, `Scene.blinds_up`). Each plays over the seconds it's given, or at once without them. A covered screen stays covered, through the scene change too, until it's revealed, and either reveal undoes either cover.

The effects don't wait: the script carries on while they play, and waits them out itself with `Thread.wait_for`.

```
Scene.fade_out(0.5)
Thread.wait_for(0.5)
Scene.enter_from(Street.lobby_door)
Scene.fade_in(0.5)
```

`Scene.flash` fills the screen with a color and fades it away, for a camera's flash or a bolt of lightning. It replaces a cover, so it's for a screen that isn't covered.

## Text over a scene

`Scene.draw_text` writes text over the scene on screen: the list on an assignment sheet, the headline of a newspaper. The text hangs from a point, or from an actor or object where it is when drawn, with its own font, size, color, alignment, width and slant. Its fonts are the game's own (see [Fonts](Fonts.md)), and part of it can take another color.

```
Scene.draw_text({ x = 145, y = 70 }, "Photos to take:\n#{008000}  • The editor.#{}", {
    font = "Savior1", size = 24, width = 400, rotation = -3.5
})
```

The text stays until the player leaves the scene. A scene that should always show it draws it in its `enter` hook.

## What a save keeps

A saved game keeps what scripts changed in each scene: the layers hidden, the walkboxes turned off, the ambient color, which lights are on, and the triggers turned off. It also keeps its objects as scripts left them, their state, whether they're shown and interactive, where they are, and their hotspots, and the characters, wherever they are.

What only lives while the player is in a scene isn't saved: its threads, the objects made while playing, the texts drawn over it, the camera. A load puts the player back in the saved scene by entering it, so its `enter` hook runs again and starts all of that afresh. That's one more reason for a scene to start what it runs, and draw what it shows, in `enter`.

