# Actor

Everything that has a place in a scene is an actor: the characters, and the scene's objects too (doors, props, spots, triggers). The `Actor` functions take the table that `Actor.define` gives back for a character, or one of a scene's object tables (`Kitchen.radio`). Some only make sense for some kinds of actor, and are an error on the others:

- Only characters walk, talk, turn, hide layers and are selected: `Actor.walk_to`, `Actor.walk_forward`, `Actor.stop_walking`, `Actor.say_line`, `Actor.face`, `Actor.lock_facing`, `Actor.unlock_facing`, `Actor.remap_animations`, the layer functions, `Actor.ignore_walkboxes` and `Actor.select`.
- Spots and triggers aren't drawn: `Actor.hide`, `Actor.show`, `Actor.set_visible`, `Actor.set_offset`, `Actor.play_animation` and `Actor.set_costume` don't take them.
- Only characters and objects are clicked: `Actor.set_interactive` and `Actor.set_use_position` take nothing else, and `Actor.set_hotspot` takes a trigger too, for its area.
- Props and triggers have no use position: nothing walks to them, is placed at them or asks for theirs.
- Only objects and props have a state: `Actor.set_state` takes nothing else.

Asked of an actor that can't, `Actor.is_walking`, `Actor.is_talking` and `Actor.is_interactive` are false, and `Actor.facing` and `Actor.state` are `nil`. Any actor can be put somewhere with `Actor.place_at`, or taken out with `Actor.remove`.

Characters and objects work alike, but they don't come from the same place, and they don't look or move the same way. The sections below say how; the [function reference](#function-reference) after them lists every function.

## Characters and objects

*To write.*

- The two kinds of actor: characters, which scripts define (`Actor.define`), and a scene's objects, which come from the scene's data file and get their tables from `Scene.define`, or which a script makes while the scene is on (`Actor.create`).
- What tells them apart: where their costume comes from (a costume file, or their own animations in the scene's data file), and what only characters do: walk, talk, follow the scene's scale curve, take its lights by default.
- Names and ids: `_id` and `_key` on the table; a character is a global by its name, an object is a field of its scene's table (`Kitchen.radio`).
- What the engine reads from an actor's table: `talk_color`, `walk_speed`, the verbs.
- The kinds of scene object: clickable objects, props, trigger zones and spots (see [Scene](Scene.md#triggers) for triggers).

## Costumes

*To write.*

- A costume file, `Costumes/<Name>.json`: its sprite sheet, and its animations, each made of layers (body, heads, eyes, hats) with their frames, offsets and triggers.
- The costume `Actor.define` dresses a character in, and changing it with `Actor.set_costume`.
- Layers: every layer is drawn unless hidden; hiding a costume's extras (a hat, the spare heads) is the game's job, as Delores's `define_actor` does.
- Where a character stands in its frame: its feet at 95% of the frame's height, which is what its position names; its hotspot is relative to the frame's center.

## Animation

*To write.*

- How a name is found: through the actor's remap first (`Actor.remap_animations`), then the exact name, then `<name>_front`, `_back` or `_right` for the way the actor faces. Facing left draws the `_right` animation mirrored: no costume has `_left` art.
- What the engine plays by itself: `stand` at rest, `walk` while walking. Everything else is the scripts': `Actor.play_animation`, once or looping, a one-off staying on its last frame, and `Actor.is_animating`.
- Objects: one animation per state (`Actor.set_state`), starting on `default`, and `instant` for the last frame at once.
- Talking heads: `head1` is the closed mouth; while an actor talks, the engine shows one of `head1` to `head5` at random, about every 0.11 s. `head6` never shows.
- Frame triggers: a frame can carry a name, and the engine calls `Game.on_animation_triggered(actor, name)` when it's reached.
- What a game adds on top, in scripts: blinking (the `blink` layer), idles (`Shared/IdleHelpers.zak`), reaching before a verb (`Shared/ActorHelpers.zak`).

## Footsteps

*To write.*

- Not an engine feature: the walk animations' frames carry a `"step"` trigger, the engine calls `Game.on_animation_triggered(actor, "step")`, and the game plays a sound at the actor (`Sound.play_at`).
- Delores's way: each character's `footstep_sound`, and `trigger_sound(self, name)` for any other trigger (`Shared/SystemHelpers.zak`).

## Facing

*To write.*

- The way an actor faces (`Actor.face`, `Actor.facing`), and what turns it: walking, arriving at an object's use position, `Actor.walk_to` with a direction, `Actor.place_at`.
- Locking: the direction shown against the real one (`Actor.lock_facing`, `Actor.unlock_facing`), for an actor behind a counter or seated.
- Facing picks the animation (see [Animation](#animation)).
- Turning toward something: a game helper (Delores's `face_toward`, by TWP's rule).

## Placing actors in scenes

*To write.*

- A character starts in no scene: `Actor.place_at` (at a position, or at an object's or spot's use position), `Actor.remove`, `Actor.in_scene`.
- The player's actor: `Actor.select`, and `Scene.enter_from`, which takes it into a scene at a door.
- Entering the current scene: `Game.on_actor_entered`, where a game starts what each character does while it's there (blinking, idles).
- Use positions: where another actor stands to use this one, from the scene's data for an object, from `Actor.set_use_position` for a character.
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
}, "CookAnimation")
Actor.place_at(Cook, Kitchen, Kitchen.stove)
```

A game usually wraps this in a helper of its own that adds what all its characters share (layers to hide, a hotspot), as Delores's `define_actor` does.

### Actor.create(table, sheet, frame)

Makes `table` a new object in the current scene, drawn with the frame `frame` of the sprite sheet `sheet`, and gives `table` back. The table gets an id (`_id`), a name (`_key`: its own if it has one, else the frame's) and its scene's id (`_scene_id`), as a scene's objects have. The object can be clicked, and is drawn in front of the scene's objects, but it stands at `{ x = 0, y = 0 }` with no hotspot until the script places it and gives it one.

It's gone when the scene is left, and a saved game doesn't keep it: to have it there every time, make it again when the scene is entered.

```
let crumb = Actor.create({
    name = "crumb",
    verb_look_at = function(self):
        Actor.say_line(Hero, "Someone had toast.")
        return nil
    end
}, "Kitchen", "crumb")
Actor.place_at(crumb, Kitchen, { x = 120, y = 150 })
Actor.set_hotspot(crumb, { x = -4, y = -4 }, { x = 4, y = 4 })
```

A table that already belongs to an actor is a runtime error. The sheet and frame aren't checked: a wrong one draws nothing.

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

### Actor.place_at(actor, scene, target)

Puts `actor` in `scene`, standing still, wherever it was before. `target` is where:

- a position (`{ x, y }`): the actor's feet go there;
- an object, a spot, or another actor: the actor goes to its use position, facing its use direction (see `Actor.use_position`). An object or spot must belong to `scene`.

The actor's direction is left as it was when `target` is a position.

```
Actor.place_at(Cook, Kitchen, Kitchen.cookSpot)
Actor.place_at(Guard, Lobby, { x = 210, y = 140 })
```

### Actor.remove(actor)

Takes `actor` out of its scene, standing still. It's in no scene, as before anything placed it: it isn't drawn, can't be clicked, and `Actor.in_scene` is false for every scene, until `Actor.place_at` puts it somewhere again.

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
- another actor: the actor stops a little short of it (30 pixels to the side, or 15 above or below), facing it.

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

Dresses `actor` in `costume`, a costume by name, from now on, and the actor stands: an animation it was playing stops, since the new costume may not have it. The costume `Actor.define` gave it is the one it starts with; set it back to that to undo the change. A costume the game doesn't have is a runtime error.

```
Actor.set_costume(Hero, "HeroWetAnimation")
Thread.wait_for(3)
Actor.set_costume(Hero, "HeroAnimation")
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

Where another actor stands to use `actor` (to talk to it, for instance), and which way it faces there, taken from `target`'s own use position: a spot, an object, or another actor. It stays put while `actor` walks around. Set it again when `actor` moves to another scene.

```
Actor.place_at(Cook, Kitchen, Kitchen.cookSpot)
Actor.set_use_position(Cook, Kitchen.counterSpot)
```

### Actor.use_position(actor)

Where another actor stands to use `actor`, and the direction it faces there, as a `{ x, y, direction }` table. An object has the use position the scene's data gives it; a spot is its own position, facing the way the scene's data gives it; a character has the one `Actor.set_use_position` last gave it, or its own feet until then.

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
