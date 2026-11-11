# Actor

Everything that has a place in a scene is an actor: the characters, and the scene's objects too (doors, props, spots, triggers). The `Actor` functions take the table that `Actor.define` gives back for a character, or one of a scene's object tables (`Kitchen.radio`). Some only make sense for some kinds of actor, and are an error on the others:

- Only characters walk, talk, turn, hide layers, change costume and are selected: `Actor.walk_to`, `Actor.walk_forward`, `Actor.stop_walking`, `Actor.say_line`, `Actor.face`, `Actor.lock_facing`, `Actor.unlock_facing`, `Actor.remap_animations`, the layer functions, `Actor.ignore_walkboxes`, `Actor.set_costume` and `Actor.select`.
- Spots and triggers aren't drawn: `Actor.hide`, `Actor.show`, `Actor.set_visible`, `Actor.set_offset` and `Actor.play_animation` don't take them.
- Only characters and objects are clicked: `Actor.set_interactive` and `Actor.set_use_position` take nothing else, and `Actor.set_hotspot` takes a trigger too, for its area.
- Props and triggers have no use position: nothing walks to them, is placed at them or asks for theirs.
- Only objects and props have a state: `Actor.set_state` takes nothing else.

Asked of an actor that can't, `Actor.is_walking`, `Actor.is_talking` and `Actor.is_interactive` are false, and `Actor.facing` and `Actor.state` are `nil`. Any actor can be put somewhere with `Actor.place`, or taken out with `Actor.remove`.

Characters and objects work alike, but they don't come from the same place, and they don't look or move the same way. The sections below say how; the [function reference](#function-reference) after them lists every function.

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

A character's costume can have up to six heads, the layers `head1` to `head6`, one mouth shape each, `head1` the closed mouth. While the character talks, the engine moves its mouth: it shows one of `head1` to `head5`, picked at random about every 0.11 seconds, and hides the others. `head6` never shows. Once the character stops talking, its heads are shown or hidden as the scripts left them, which is why a game hides every head but `head1` when it defines the character (see [Costumes](#costumes)).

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

*To write.*

- Not an engine feature: the walk animations' frames carry a `"step"` trigger, the engine calls `Game.on_animation_triggered(actor, "step")`, and the game plays a sound at the actor (`Sound.play_at`).
- Delores's way: each character's `footstep_sound`, and `trigger_sound(self, name)` for any other trigger (`shared/SystemHelpers.zak`).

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

## Function reference

Most functions here make a change and return `nil` right away: the change is made at once, and the function never waits for what follows from it. A walk, a line of dialogue, or an animation keeps going on its own while the script carries on. To wait for one to finish, a thread (see [Threads](https://passiomatic.github.io/elm-zak/language/Threads.html)) calls the matching wait from the [Thread](Thread.md) page: `Thread.wait_while_walking`, `Thread.wait_while_talking`, or `Thread.wait_while_animating`.

```
Actor.walk_to(Cook, Kitchen.stove)
Thread.wait_while_walking(Cook)
Actor.say_line(Cook, "Order up!")
```

The query functions (`position`, `facing`, `is_walking`, ...) read the actor as it is now: a query right after a function that starts or stops a walk, a line, or an animation already sees the change.

A few conventions hold for the whole page:

- A **position** is a `{ x, y }` table in scene pixels, with `y` growing downward. A character's position is where its feet are.
- A **direction** is one of the strings `"Front"`, `"Back"`, `"Left"`, or `"Right"`.
- Passing the wrong kind of value (a number where an actor goes, an unknown direction) is a runtime error.

### Actor.define(name, table, costume)

Adds a new character to the game, with `table` as its own, dressed in `costume`, a costume by name, and gives `table` back. The character gets an id (`_id`) and its name (`_key`) on the table, and `name` becomes a global, so the character can be reached by name everywhere. It's in the game at once, in no scene, so the `Actor` functions can act on it on the next line.

`costume` can be left out, or `nil`: the character then shows nothing until `Actor.set_costume` dresses it. A costume the game doesn't have is a runtime error.

```
Actor.define("Cook", {
    talk_color = "#c69c6dff",
    walk_speed = 60
}, "Cook")
Actor.place(Cook, Kitchen, Kitchen.stove)
```

A game usually wraps this in a helper of its own that adds what all its characters share (layers to hide, a hotspot), as Delores's `define_actor` does.

### Actor.select(actor)

Makes `actor` the one the player controls: the one who walks where the player clicks, uses the verbs, and enters a scene with `Scene.enter_from`. Select an actor before entering the first scene.

```
Actor.select(Hero)
Scene.enter_from(Kitchen.backDoor)
```

### Actor.current()

The actor the player controls, as set by `Actor.select`. An error if no actor has been selected yet.

```
Actor.say_line(Actor.current(), "I don't think so.")
```

### Actor.place(actor, scene, target)

Puts `actor` in `scene`, standing still, wherever it was before. `target` is where:

- a position (`{ x, y }`): the actor's feet go there;
- an object, a spot, or another actor: the actor goes to its use position, facing its use direction (see `Actor.use_position`). An object or spot must belong to `scene`. A character with no use position is an error.

The actor's direction is left as it was when `target` is a position.

```
Actor.place(Cook, Kitchen, Kitchen.cookSpot)
Actor.place(Guard, Lobby, { x = 210, y = 140 })
```

### Actor.remove(actor)

Takes `actor` out of its scene, standing still. It's in no scene, as before anything placed it: it isn't drawn, can't be clicked, and `Actor.in_scene` is false for every scene, until `Actor.place` puts it somewhere again.

```
Actor.remove(Guard)   # gone on his break
```

### Actor.in_scene(actor, scene)

True if `actor` is in `scene`.

```
if Actor.in_scene(Guard, Lobby):
    Actor.say_line(Guard, "Halt!")
end
```

### Actor.walk_to(actor, target, direction)

Starts `actor` walking to `target`, along the scene's walkboxes:

- a position (`{ x, y }`): its feet end there. With `direction`, the actor turns that way on arrival.
- an object or a spot: the actor walks to its use position and faces its use direction (see `Actor.use_position`).
- another actor: to its use position, facing its use direction, if `Actor.set_use_position` gave it one. Without one, the actor stops a little short of it (30 pixels to the side, or 15 above or below), facing it.

`direction` only goes with a position: walking to an object or an actor already decides which way the actor faces. The actor walks at its table's `walk_speed`, in scene pixels per second, or at 86 without one; the speed is read when the walk starts. A walk replaces any walk under way. `Actor.is_walking(actor)` is `true` from this call on, until the actor arrives; a walk to where the actor already stands arrives on the next frame.

```
Actor.walk_to(Cook, Kitchen.stove)
Actor.walk_to(Hero, { x = 120, y = 150 }, "Back")
Actor.walk_to(Guard, Hero)
```

### Actor.walk_forward(actor, distance)

Starts `actor` walking `distance` pixels the way it's facing, as `Actor.walk_to` does.

```
Actor.face(Hero, "Back")
Actor.walk_forward(Hero, 8)
```

### Actor.stop_walking(actor)

Stops `actor` where it is. `Actor.is_walking(actor)` is `false` from this call on.

```
Actor.stop_walking(Guard)
```

### Actor.is_walking(actor)

True while `actor` is walking.

```
if not Actor.is_walking(Cook):
    Actor.say_line(Cook, "Order up!")
end
```

### Actor.position(actor)

Where `actor` is in its scene, as a `{ x, y }` table: a character's feet, an object's own position.

Each call gives a new table, so one you keep stays where the actor was when you asked, even after the actor moves on.

```
let spot = Actor.position(Kitchen.stove)
let start = Actor.position(Hero)
```

### Actor.closest_reachable_point(actor, point)

Where `actor` would end up if sent to `point`, as a `{ x, y }` table: `point` itself if the character can walk there, else the closest point it can reach. Only the walkboxes connected to the ones it stands on count, so a point beyond a wall it can't get around lands on its own side. A character that ignores the walkboxes reaches any point. `nil` for an object.

```
let size = Scene.size(Scene.current())
let spot = Actor.closest_reachable_point(Hero, { x = Random.number(0, size.x), y = size.y - 20 })
```

A value that isn't a position is a runtime error.

### Actor.ignore_walkboxes(actor)

From now on, `actor` ignores the scene's walkboxes and walks in a straight line to wherever it's sent.

```
Actor.ignore_walkboxes(Ghost)
```

### Actor.face(actor, direction)

Turns `actor` to face `direction` at once.

```
Actor.face(Hero, "Front")
```

### Actor.facing(actor)

The direction `actor` is shown facing: its locked direction while it has one (see `Actor.lock_facing`), otherwise the way it's really facing.

```
if Actor.facing(Hero) == "Back":
    Actor.say_line(Hero, "I can't see it from here.")
end
```

### Actor.lock_facing(actor, direction)

From now on, `actor` is shown facing `direction` whatever it does, walking included, until `Actor.unlock_facing`. The way it's really facing keeps changing underneath, and shows again once unlocked.

```
Actor.lock_facing(Cook, "Front")   # behind the counter, always facing the customers
```

### Actor.unlock_facing(actor)

Undoes `Actor.lock_facing`: `actor` is shown facing the way it really faces again.

```
Actor.unlock_facing(Cook)
```

### Actor.say_line(actor, line, ...)

Makes `actor` say each `line`, one after the other, above its head in its `talk_color`. Each line stays up for about two seconds, plus a little more for each character. Replaces whatever the actor was saying, lines still to come included. A `nil` line is skipped, and with no lines left nothing happens. The lines can also come as one array.

`Actor.is_talking(actor)` is `true` from this call on, until the last line is over.

```
Actor.say_line(Hero, "Nice place.")
Actor.say_line(Cook, "What'll it be?", "We're out of pie.")
Actor.say_line(Cook, ["What'll it be?", "We're out of pie."])
```

### Actor.shut_up()

Stops every actor talking, lines still to come included.

```
Actor.shut_up()
```

### Actor.is_talking(actor)

True while `actor` is saying a line.

```
if not Actor.is_talking(Hero):
    Actor.say_line(Hero, "Hello?")
end
```

### Actor.play_animation(actor, animation, loop = false)

Plays `animation` from `actor`'s costume, once, or over and over with `loop`. When the costume has no animation called exactly `animation`, the one for the direction the actor is facing plays: `"kick"` while facing back plays `"kick_back"`. A one-off animation stays on its last frame once it's over.

`Actor.is_animating(actor)` is `true` from this call on, until a one-off animation is over; a looping one plays until something replaces it. `"stand"` is the actor at rest, and never counts as animating.

```
Actor.play_animation(Cook, "cooking", true)
Thread.wait_for(2)
Actor.play_animation(Cook, "stand")
```

### Actor.is_animating(actor)

True while `actor` plays an animation other than `"stand"`: a one-off one that isn't over yet, or a looping one.

```
if not Actor.is_animating(Kitchen.toaster):
    Actor.set_state(Kitchen.toaster, "pop")
end
```

### Actor.remap_animations(actor, remaps)

From now on, `actor` shows another animation in place of each one named in `remaps`, a table of animation names: walking on a ladder shows `"climb_walk"` where it would show `"walk"`. The facing suffix still comes after: facing back, `"climb_walk_back"`. Animations not in `remaps` are left alone, and a remapped name isn't looked up in `remaps` again. Each call replaces the whole table, and `{}` clears it. The change shows at once, even halfway through a walk.

```
Actor.lock_facing(Hero, BACK)
Actor.remap_animations(Hero, { stand = "climb_stand", walk = "climb_walk" })
...
Actor.remap_animations(Hero, {})
Actor.unlock_facing(Hero)
```

### Actor.set_costume(actor, costume)

Dresses the character `actor` in `costume`, a costume by name, from now on, and the actor stands: an animation it was playing stops, since the new costume may not have it. The costume `Actor.define` gave it is the one it starts with; set it back to that to undo the change. A costume the game doesn't have is a runtime error.

```
Actor.set_costume(Hero, "HeroWet")
Thread.wait_for(3)
Actor.set_costume(Hero, "Hero")
```

### Actor.hide_layer(actor, layer)

Hides the layer called `layer` in `actor`'s costume (a hat, a pair of eyes, one of several heads).

```
Actor.hide_layer(Hero, "hat")
```

### Actor.show_layer(actor, layer)

Shows the layer called `layer` in `actor`'s costume.

```
Actor.show_layer(Hero, "hat")
```

### Actor.set_layer_visible(actor, layer, visible)

Shows or hides the layer called `layer` in `actor`'s costume.

```
Actor.set_layer_visible(Hero, "hat", wearing_hat)
```

### Actor.set_state(object, state, instant = false)

Puts `object` in `state`, a name like `"open"` or `"on"`, and plays the animation of the same name. With `instant`, the object shows that animation's last frame right away instead. The state `"gone"` also makes the object non-interactive (see `Actor.set_interactive`).

`Actor.state(object)` reads the new state from this call on. A state the object has no animation for draws nothing, with a warning in the browser console.

```
Actor.set_state(Kitchen.radio, "on")
Actor.set_state(Lobby.frontDoor, "open", true)
```

### Actor.state(object)

The state `object` is in, as a string, or `nil` if it has none. Always `nil` for a character, a spot or a trigger.

```
if Actor.state(Kitchen.radio) == "on":
    Actor.say_line(Hero, "Nice tune.")
end
```

### Actor.set_interactive(object, interactive)

Whether the player can point at and click `object`. Setting an object's state to `"gone"` turns this off; this turns it back on.

```
Actor.set_interactive(Kitchen.knife, false)
```

### Actor.is_interactive(object)

True if the player can point at and click `object`. Always false for a prop, a spot or a trigger.

```
if not Actor.is_interactive(Kitchen.knife):
    Actor.say_line(Hero, "Someone took the knife.")
end
```

### Actor.hide(object)

Hides `object`. A hidden actor or object isn't drawn and can't be clicked. Whether it's interactive is left as it was, so showing it again makes it clickable again if it was before.

```
Actor.hide(Lobby.poster)
```

### Actor.show(object)

Shows `object` again.

```
Actor.show(Lobby.poster)
```

### Actor.set_visible(object, visible)

Shows or hides `object`, as `Actor.show` and `Actor.hide` do.

```
Actor.set_visible(Lobby.poster, Random.pick([true, false]))
```

### Actor.set_offset(object, offset, time = 0, curve = "linear")

Shifts what's drawn of `object`, its hotspot, and its use position by `offset`, a `{ x, y }` table in pixels, while its position stays where it is. Replaces any earlier offset; `{ x = 0, y = 0 }` puts the object back.

With no `time`, the shift is immediate. With `time` in seconds, the object slides from its current offset to the new one, along `curve`: `"linear"`, `"ease_in"`, `"ease_out"`, or `"ease_inout"`. The call doesn't wait for the slide to finish: wait `time` seconds for that.

```
Actor.set_offset(Kitchen.drawer, { x = 0, y = 6 })
Actor.set_offset(Lobby.elevator, { x = 0, y = -40 }, 1.5, "ease_inout")
Thread.wait_for(1.5)
```

### Actor.set_hotspot(actor, top_left, bottom_right)

Sets the area of `actor` the player can point at and click, as the rectangle between two corners, each a `{ x, y }` table. The corners are relative to the actor's position: for a character, the center of its costume's frame; for an object, its own position. `y` grows downward. For a trigger, it's the area the selected actor walks into and out of.

```
Actor.set_hotspot(Cook, { x = -18, y = -25 }, { x = 18, y = 45 })
```

### Actor.set_use_position(actor, target)

Where another actor stands to use `actor` (to talk to it, for instance), and which way it faces there, taken from `target`'s own use position: a spot, an object, or another actor that has one. It stays put while `actor` walks around. Set it again when `actor` moves to another scene.

```
Actor.place(Cook, Kitchen, Kitchen.cookSpot)
Actor.set_use_position(Cook, Kitchen.counterSpot)
```

### Actor.use_position(actor)

Where another actor stands to use `actor`, and the direction it faces there, as a `{ x, y, direction }` table. An object has the use position the scene's data gives it; a spot is its own position, facing the way the scene's data gives it; a character has the one `Actor.set_use_position` last gave it, or none until then: `nil`.

```
let use = Actor.use_position(Kitchen.stove)
Actor.walk_to(Cook, { x = use.x, y = use.y }, use.direction)
```

### Actor.in_trigger(actor, trigger)

True if `actor`'s feet are inside `trigger`'s area. An actor in another scene than the trigger's is never inside it. `trigger` must be a trigger.

```
if Actor.in_trigger(Hero, Lobby.doormat):
    Actor.say_line(Guard, "Wipe your feet.")
end
```
