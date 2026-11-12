# Defining and using actors

Everything that has a place in a scene is an actor: the characters, and the scene's objects too (doors, props, spots, triggers). The `Actor` functions take the table that `Actor.define` gives back for a character, or one of a scene's object tables (`Kitchen.radio`).

Not every actor can do everything. Only characters walk, talk and turn; spots and triggers aren't drawn; only characters and objects are clicked. A function asked to do what an actor can't is a runtime error, and a question about it gets a plain answer (`false`, or `nil`). The [Actor function reference](ActorReference.md) says, for each function, which actors it works on.

Characters and objects work alike, but they don't come from the same place, and they don't look or move the same way. The sections below say how.

## Characters and objects

A **character** is made by a script, with `Actor.define`. The table it's given is the character's own, its name becomes a global (`Cook`), and it starts in no scene, until `Actor.place` puts it in one.

A scene's **objects** come from the scene's data file, which gives each one its position, hotspot, use position and animations. They're in the game before any script runs. `Scene.define` gives each one a table, a field of the scene's table (`Kitchen.radio`). An object the scene's table leaves out gets an empty table, so scripts can still reach it, but the player can't click it. A script can also make an object while its scene is on, with `Scene.create_object`; that one is gone when the scene is left.

The engine writes an actor's id, `_id`, and its name, `_key`, on its table. An object's table also gets its scene's id, `_scene_id`.

Besides walking and talking, characters and objects differ in how they look:

- **Costume**: a character wears a costume file, and can change it (see [Costumes](#costumes)). An object's animations are its own, in the scene's data file, drawn from the scene's sprite sheet.
- **Size**: a character grows or shrinks along the scene's scale curve, by how low its feet are. An object is always drawn at its own size.
- **Light**: a character is lit by the scene's lights and ambient color. An object is drawn as it's painted.

The engine reads a few fields of an actor's table itself:

| Field | Of | What it is |
|---|---|---|
| `talk_color` | a character | The color of its lines, a `"#rrggbb"` or `"#rrggbbaa"` string. White without one. |
| `walk_speed` | a character | How fast it walks, in scene pixels per second. 86 without one. |
| `initial_state` | an object | The state it starts in (see [Scene](Scene.md#scenedefinename-table)). |
| `trigger_enter`, `trigger_leave` | a trigger | Called when the player's actor walks in or out (see [Scene](Scene.md#triggers)). |

Everything else on the table, the verb handlers included, is the game's own: its scripts read it, and decide what a click does (see [Input](Input.md)).

A scene's data file gives each object one of four kinds:

- **Objects**, the default: drawn and clicked, with a hotspot, a use position and a state.
- **Props**: scenery, drawn and with a state, but never clicked.
- **Spots**: places to stand, facing a given way. Not drawn: they're where `Actor.place` and `Actor.walk_to` send a character.
- **Triggers**: areas, not drawn, that react when the player's actor walks into or out of them.

## Costumes

A costume is everything a character can look like. Each one is a file, `Costumes/<Name>.json`, and its name is the file's: `Costumes/Cook.json` is the costume `"Cook"`. Run `make manifest` after adding one: the game only loads the costumes the manifest lists.

The file names a sprite sheet, and lists the animations, each cut from that sheet:

```json
{
    "sheet": "Cook",
    "animations": [
        {
            "name": "stand_front",
            "layers": [
                { "name": "body", "frames": ["fstand_body1"] },
                { "name": "head1", "frames": ["fstand_head1"] },
                { "name": "hat", "frames": ["fstand_hat"] }
            ]
        },
        {
            "name": "walk_right",
            "layers": [
                {
                    "name": "body",
                    "fps": 12,
                    "frames": ["rwalk_body1", "rwalk_body2", "rwalk_body3", "rwalk_body4"],
                    "triggers": [null, "step", null, "step"]
                },
                {
                    "name": "head1",
                    "fps": 12,
                    "frames": ["rstand_head1", "rstand_head1", "rstand_head1", "rstand_head1"],
                    "offsets": [{ "x": 0, "y": -1 }, { "x": 0, "y": 0 }, { "x": 0, "y": -1 }, { "x": 0, "y": 0 }]
                }
            ]
        }
    ]
}
```

An animation is a stack of **layers**, drawn in order, the first at the back: a body, then the heads, the eyes, a hat. Each layer has its own frames, by their names in the sheet, and plays them all at once with the others. Next to its frames, a layer can have:

- `fps`: how many frames it shows a second, 10 without one. Each layer keeps its own pace: to play a whole animation faster, give every layer the same `fps`.
- `offsets`: how far each frame is shifted, in pixels, `y` growing downward. A head bobs with the walk this way, without art of its own for each step.
- `triggers`: a name for each frame, or `null`. When the frame is reached, the engine calls `Game.on_animation_triggered` (see [Animation](#animation)).

An animation can also be a plain list of `frames`, with no layers, when there's nothing to stack. It then has its own `fps`, and its own `triggers`.

`Actor.define` dresses a character in its first costume, and `Actor.set_costume` changes it. Every frame of a costume's sheet is the same size, and the character's position is its feet: halfway across the frame, and 95% of the way down. A character's hotspot is measured from the frame's center instead (see `Actor.set_hotspot`).

Every layer is drawn unless a script hides it. A costume often holds more than shows at once: a hat that's worn later, the spare heads a talking character switches between (see [Animation](#animation)), eyes that look left or right. Hiding those when the character is defined is the game's job, with `Actor.hide_layer`:

```
Actor.define("Cook", { talk_color = "#c69c6dff" }, "Cook")
Actor.hide_layer(Cook, "hat")
for head in ["head2", "head3", "head4", "head5", "head6"]:
    Actor.hide_layer(Cook, head)
end
```

A layer stays hidden in every animation, until `Actor.show_layer`.

## Animation

An actor shows one animation at a time, by name. The engine looks a name up in the actor's costume in three steps:

1. Through the actor's remaps, if `Actor.remap_animations` gave it some: on a ladder, `"walk"` is looked up as `"climb_walk"`.
2. The name exactly: `"kick_back"`.
3. The name with the suffix for the way the actor is shown facing: `"kick"` facing back is `"kick_back"`. The suffixes are `_front`, `_back` and `_right`. Facing left uses the `_right` animation, drawn mirrored, so a costume needs no art for the left.

It looks the name up again on every frame, so an actor that turns while playing `"kick"` goes on with the `"kick"` for its new direction.

The engine plays two animations by itself: `"walk"`, looping, while a character walks, and `"stand"` once it stops. A walk replaces whatever the character was playing. Every other animation is the scripts' to play, with `Actor.play_animation`, once or looping. A one-off animation stays on its last frame once it's over, and doesn't go back to `"stand"` by itself: to show the actor at rest again, play `"stand"`.

```
Actor.play_animation(Cook, "kick")
Thread.wait_while_animating(Cook)
Actor.play_animation(Cook, "stand")
```

An object doesn't face any way. Its animations are its states, one each, by name, in the scene's data file. It starts on `"default"`, or on its `initial_state` (see [Scene](Scene.md#scenedefinename-table)). `Actor.set_state` puts it in another state, and plays that state's animation: once, or looping when the data file marks it `"loop": 1`, like a fire. Its third argument, `instant`, is `false` when left out. With `true`, the object shows the animation's last frame at once, without playing it: a door that's already open when the scene is entered.

```
Actor.set_state(Lobby.frontDoor, "open")         # the door swings open
Actor.set_state(Lobby.frontDoor, "open", true)   # the door is open already
```

### Talking heads

The engine treats the layers named `head1` to `head5` as a character's heads, one mouth shape each, `head1` the closed mouth. While the character talks, the engine moves its mouth: it shows one of them, picked at random about every 0.11 seconds, and hides the others. A costume can have fewer heads: one it lacks shows as `head1`. Any other layer, a `head6` included, is an ordinary layer, and doesn't move with the mouth. Once the character stops talking, its heads are shown or hidden as the scripts left them, which is why a game hides every head but `head1` when it defines the character (see [Costumes](#costumes)).

A character whose scripts hide `head1` too keeps the heads the scripts chose, talking or not: one that rests on another set of heads.

### Frame triggers

A frame can carry a name, in its layer's `triggers` (see [Costumes](#costumes)). When an actor in the current scene reaches that frame, the engine calls the game's [`Game.on_animation_triggered(actor, name)`](Game.md#gameon_animation_triggeredactor-name), even when the layer is hidden. The names mean nothing to the engine: the game decides what each one does, most often a sound timed to the frame (see [Footsteps](#footsteps)).

### What a game adds

A character can look more alive than the engine makes it, with a few threads of the game's own. Blinking, for one, is a `blink` layer shown for a moment every few seconds:

```
let start_blinking = fn(actor):
    Thread.start(fn():
        while true:
            Thread.wait_for(Random.number(3.0, 4.0))
            Actor.show_layer(actor, "blink")
            Thread.wait_for(0.25)
            Actor.hide_layer(actor, "blink")
        end
    end)
end
```

The same way, Delores's port glances around and plays idle animations while a character stands still, and plays a short reach before a verb that reaches for something. Each one is a game helper built on `Actor.play_animation` and the layer functions, not part of the engine.

## Footsteps

Footsteps aren't an engine feature: the costume times them, and the game plays them. A walk animation carries a `"step"` trigger on each frame where a foot lands (see [Costumes](#costumes)), and the engine calls `Game.on_animation_triggered(actor, "step")` every time one is reached. The game then plays a sound with `Sound.play_at`, which plays it where the actor is: louder near the middle of the screen, and from the left or the right.

To give each character its own steps, keep its sounds on its table, and pick one at random for each step:

```
Actor.define("Cook", {
    footstep_sounds = [
        Sound.define("footsteps/heavy-1.mp3"),
        Sound.define("footsteps/heavy-2.mp3")
    ]
}, "Cook")

Game.on_animation_triggered = fn(actor, name):
    if name == "step":
        if "footstep_sounds" in actor:
            Sound.play_at(Random.pick(actor.footstep_sounds), actor)
        end
    end
end
```

A character without `footstep_sounds` walks silently. The check also covers the scene's objects: the engine calls the same handler for their animations' triggers.

Any other sound timed to a frame works the same way: a coin flipped, a can kicked. The costume names the frame (`"kick_can"`), and the handler plays the sound for that name. Delores's port gives each character a `trigger_sound(self, name)` handler of its own for those, and calls it from `Game.on_animation_triggered` for every name but `"step"`.

## Facing

*To write.*

- The way an actor faces (`Actor.face`, `Actor.facing`), and what turns it: walking, arriving at an object's use position, `Actor.walk_to` with a direction, `Actor.place`.
- Locking: the direction shown against the real one (`Actor.lock_facing`, `Actor.unlock_facing`), for an actor behind a counter or seated.
- Facing picks the animation (see [Animation](#animation)).
- Turning toward something: a game helper (Delores's `face_toward`, by TWP's rule).

## Placing actors in scenes

*To write.*

- A character starts in no scene: `Actor.place` (at a position, or at an object's or spot's use position), `Actor.remove`, `Actor.in_scene`.
- The player's actor: `Actor.select`, and `Scene.enter_from`, which takes it into a scene at a door.
- Entering the current scene: `Game.on_actor_entered`, where a game starts what each character does while it's there (blinking, idles).
- Use positions: where another actor stands to use this one, from the scene's data for an object, from `Actor.set_use_position` for a character. A character without one is walked up to instead.
- Drawing order: characters by how low their feet are, objects by their `zOrder` in the scene's data.

## Walking

*To write.*

- Walkboxes: the walk follows the scene's walkboxes, and stays in the region the actor stands in; `Actor.ignore_walkboxes` turns them off.
- Where a walk ends: a position, an object's use position, or a little short of another actor.
- Arriving: `Game.on_actor_arrived`, and waiting with `Thread.wait_while_walking`.
- The player's double click walks faster.

## Talking

*To write.*

- `Actor.say_line`: the lines' color (`talk_color`), how long each stays up, and replacing what the actor was saying.
- Waiting for a line (`Thread.wait_while_talking`), and `Actor.shut_up`.
- Conversations are [Yack](Yack.md)'s.

## Clicking

*To write.*

- What the player can point at: an actor's hotspot (`Actor.set_hotspot`), whether it's interactive (`Actor.set_interactive`, the `"gone"` state), and whether it's shown (`Actor.hide`, `Actor.show`).
- What a click does is the game's (see [Input](Input.md)).
