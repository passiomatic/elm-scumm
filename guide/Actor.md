# Actor

Everything that has a place in a scene is an actor: the characters, and the scene's objects too (doors, props, spots, triggers). The `Actor` functions take the table that `define_actor` gives back for a character, or one of a scene's object tables (`Kitchen.radio`), and work the same way on both. A few of them are only useful on objects and name their argument `object`, but none of them refuses a character.

Most functions here ask the engine for a change and return `nil` right away: the change is applied at the start of the next frame, and the function never waits for it. A walk, a line of dialogue, or an animation keeps going on its own while the script carries on. To wait for one to finish, a thread (see [Threads](https://passiomatic.github.io/elm-zak/language/Threads.html)) calls the matching wait: `Actor.wait_while_walking`, `Actor.wait_while_talking`, or `Actor.wait_while_animating`.

```
Actor.walk_to(Cook, Kitchen.stove)
Actor.wait_while_walking(Cook)
Actor.say_line(Cook, "Order up!")
```

The query functions (`position`, `facing`, `is_walking`, ...) read values the engine refreshes every frame. The functions that start or stop a walk, a line, or an animation update `is_walking`, `is_talking`, and `is_animating` at once, so a query right after them already sees the change.

A few conventions hold for the whole page:

- A **position** is a `{ x, y }` table in scene pixels, with `y` growing downward. A character's position is where its feet are.
- A **direction** is one of the strings `"Front"`, `"Back"`, `"Left"`, or `"Right"`.
- Passing the wrong kind of value (a number where an actor goes, an unknown direction) is a runtime error.

## Actor.select(actor)

Makes `actor` the one the player controls: the one who walks where the player clicks, uses the verbs, and enters a scene with `Scene.enter_from`. Select an actor before entering the first scene.

```
Actor.select(Hero)
Scene.enter_from(Kitchen.backDoor)
```

## Actor.current()

The actor the player controls, as set by `Actor.select`. An error if no actor has been selected yet.

```
Actor.say_line(Actor.current(), "I don't think so.")
```

## Actor.place_at(actor, scene, target)

Puts `actor` in `scene`, standing still, wherever it was before. `target` is where:

- a position (`{ x, y }`): the actor's feet go there;
- an object, a spot, or another actor: the actor goes to its use position, facing its use direction (see `Actor.use_position`). An object or spot must belong to `scene`.

The actor's direction is left as it was when `target` is a position.

```
Actor.place_at(Cook, Kitchen, Kitchen.cookSpot)
Actor.place_at(Guard, Lobby, { x = 210, y = 140 })
```

## Actor.in_scene(actor, scene)

True if `actor` is in `scene`.

```
if Actor.in_scene(Guard, Lobby):
    Actor.say_line(Guard, "Halt!")
end
```

## Actor.walk_to(actor, target, direction)

Starts `actor` walking to `target`, along the scene's walkboxes:

- a position (`{ x, y }`): its feet end there. With `direction`, the actor turns that way on arrival.
- an object or a spot: the actor walks to its use position and faces its use direction (see `Actor.use_position`).
- another actor: the actor stops a little short of it (30 pixels to the side, or 15 above or below), facing it.

`direction` only goes with a position: walking to an object or an actor already decides which way the actor faces. A walk replaces any walk under way. `Actor.is_walking(actor)` is `true` from this call on, until the actor arrives.

```
Actor.walk_to(Cook, Kitchen.stove)
Actor.walk_to(Hero, { x = 120, y = 150 }, "Back")
Actor.walk_to(Guard, Hero)
```

## Actor.walk_forward(actor, distance)

Starts `actor` walking `distance` pixels the way it's facing, as `Actor.walk_to` does.

```
Actor.face(Hero, "Back")
Actor.walk_forward(Hero, 8)
```

## Actor.stop_walking(actor)

Stops `actor` where it is. `Actor.is_walking(actor)` is `false` from this call on.

```
Actor.stop_walking(Guard)
```

## Actor.is_walking(actor)

True while `actor` is walking.

```
if not Actor.is_walking(Cook):
    Actor.say_line(Cook, "Order up!")
end
```

## Actor.wait_while_walking(actor)

Waits until `actor` isn't walking any more, DeloresDev's `breakwhilewalking`. It waits at least until the next frame, when a walk asked for just before has started, and the engine checks on every frame after that.

Like any wait, only a thread can call it, and only as a statement of its own (see [Threads](https://passiomatic.github.io/elm-zak/language/Threads.html)).

```
Actor.walk_to(Cook, Kitchen.stove)
Actor.wait_while_walking(Cook)
```

## Actor.position(actor)

Where `actor` is in its scene, as a `{ x, y }` table: a character's feet, an object's own position.

The engine updates this same table in place as the actor moves: copy `x` and `y` out of it to keep a position that doesn't change.

```
let spot = Actor.position(Kitchen.stove)
let start = { x = Actor.position(Hero).x, y = Actor.position(Hero).y }
```

## Actor.use_walkbox_set(actor, use_walkboxes)

With `false`, `actor` ignores the scene's walkboxes and walks in a straight line to wherever it's sent. `true` brings the walkboxes back.

```
Actor.use_walkbox_set(Ghost, false)
```

## Actor.face(actor, direction)

Turns `actor` to face `direction` at once.

```
Actor.face(Hero, "Front")
```

## Actor.facing(actor)

The direction `actor` is shown facing: its locked direction while it has one (see `Actor.lock_facing`), otherwise the way it's really facing.

```
if Actor.facing(Hero) == "Back":
    Actor.say_line(Hero, "I can't see it from here.")
end
```

## Actor.lock_facing(actor, direction)

From now on, `actor` is shown facing `direction` whatever it does, walking included, until `Actor.unlock_facing`. The way it's really facing keeps changing underneath, and shows again once unlocked.

```
Actor.lock_facing(Cook, "Front")   # behind the counter, always facing the customers
```

## Actor.unlock_facing(actor)

Undoes `Actor.lock_facing`: `actor` is shown facing the way it really faces again.

```
Actor.unlock_facing(Cook)
```

## Actor.say_line(actor, line, ...)

Makes `actor` say each `line`, one after the other, above its head in its `talk_color`. Each line stays up for about two seconds, plus a little more for each character. Replaces whatever the actor was saying, lines still to come included. A `nil` line is skipped, and with no lines left nothing happens. The lines can also come as one array.

`Actor.is_talking(actor)` is `true` from this call on, until the last line is over.

```
Actor.say_line(Hero, "Nice place.")
Actor.say_line(Cook, "What'll it be?", "We're out of pie.")
Actor.say_line(Cook, ["What'll it be?", "We're out of pie."])
```

## Actor.shut_up()

Stops every actor talking, lines still to come included.

```
Actor.shut_up()
```

## Actor.is_talking(actor)

True while `actor` is saying a line.

```
if not Actor.is_talking(Hero):
    Actor.say_line(Hero, "Hello?")
end
```

## Actor.wait_while_talking(actor)

Waits until `actor` has said its lines, DeloresDev's `breakwhiletalking`. Like `Actor.wait_while_walking`, it waits at least until the next frame.

```
Actor.say_line(Hero, "Hello?")
Actor.wait_while_talking(Hero)
```

## Actor.play_animation(actor, animation, loop = false)

Plays `animation` from `actor`'s costume, once, or over and over with `loop`. When the costume has no animation called exactly `animation`, the one for the direction the actor is facing plays: `"kick"` while facing back plays `"kick_back"`. A one-off animation stays on its last frame once it's over.

`Actor.is_animating(actor)` is `true` from this call on, until a one-off animation is over; a looping one plays until something replaces it. `"stand"` is the actor at rest, and never counts as animating.

```
Actor.play_animation(Cook, "cooking", true)
Thread.wait_for(2)
Actor.play_animation(Cook, "stand")
```

## Actor.is_animating(actor)

True while `actor` plays an animation other than `"stand"`: a one-off one that isn't over yet, or a looping one.

```
if not Actor.is_animating(Kitchen.toaster):
    Actor.set_state(Kitchen.toaster, "pop")
end
```

## Actor.wait_while_animating(actor)

Waits until `actor` isn't animating any more (see `Actor.is_animating`), DeloresDev's `breakwhileanimating`: until a one-off animation is over. A looping one never ends on its own, so neither does the wait. Like `Actor.wait_while_walking`, it waits at least until the next frame.

```
Actor.set_state(Kitchen.toaster, "pop")
Actor.wait_while_animating(Kitchen.toaster)
```

## Actor.set_costume(actor, costume)

Dresses `actor` in `costume`, a costume by name, from now on. The actor's `default_costume` is the one it starts with; set it back to that to undo the change.

```
Actor.set_costume(Hero, "HeroWetAnimation")
Thread.wait_for(3)
Actor.set_costume(Hero, "HeroAnimation")
```

## Actor.hide_layer(actor, layer, hidden = true)

Hides the layer called `layer` in `actor`'s costume (a hat, a pair of eyes, one of several heads). With `false`, shows it instead.

```
Actor.hide_layer(Hero, "hat")
```

## Actor.show_layer(actor, layer, shown = true)

Shows the layer called `layer` in `actor`'s costume. With `false`, hides it instead.

```
let wearing_hat = true
Actor.show_layer(Hero, "hat", wearing_hat)
```

## Actor.set_state(object, state, instant = false)

Puts `object` in `state`, a name like `"open"` or `"on"`, and plays the animation of the same name. With `instant`, the object shows that animation's last frame right away instead. The state `"gone"` also makes the object non-interactive (see `Actor.set_interactive`).

`Actor.state(object)` reads the new state from this call on. A state the object has no animation for draws nothing, with a warning in the browser console.

```
Actor.set_state(Kitchen.radio, "on")
Actor.set_state(Lobby.frontDoor, "open", true)
```

## Actor.state(object)

The state `object` is in, as a string, or `nil` if it has none.

```
if Actor.state(Kitchen.radio) == "on":
    Actor.say_line(Hero, "Nice tune.")
end
```

## Actor.set_interactive(object, interactive)

Whether the player can point at and click `object`. Setting an object's state to `"gone"` turns this off; this turns it back on.

```
Actor.set_interactive(Kitchen.knife, false)
```

## Actor.is_interactive(object)

True if the player can point at and click `object`.

```
if not Actor.is_interactive(Kitchen.knife):
    Actor.say_line(Hero, "Someone took the knife.")
end
```

## Actor.set_visible(object, visible)

Shows or hides `object`. A hidden actor or object isn't drawn and can't be clicked. Whether it's interactive is left as it was, so showing it again makes it clickable again if it was before.

```
Actor.set_visible(Lobby.poster, false)
```

## Actor.set_offset(object, offset, time = 0, curve = "linear")

Shifts what's drawn of `object`, its hotspot, and its use position by `offset`, a `{ x, y }` table in pixels, while its position stays where it is. Replaces any earlier offset; `{ x = 0, y = 0 }` puts the object back.

With no `time`, the shift is immediate. With `time` in seconds, the object slides from its current offset to the new one, along `curve`: `"linear"`, `"ease_in"`, `"ease_out"`, or `"ease_inout"`. The call doesn't wait for the slide to finish: wait `time` seconds for that.

```
Actor.set_offset(Kitchen.drawer, { x = 0, y = 6 })
Actor.set_offset(Lobby.elevator, { x = 0, y = -40 }, 1.5, "ease_inout")
Thread.wait_for(1.5)
```

## Actor.set_hotspot(actor, top_left, bottom_right)

Sets the area of `actor` the player can point at and click, as the rectangle between two corners, each a `{ x, y }` table. The corners are relative to the actor's position: for a character, the center of its costume's frame; for an object, its own position. `y` grows downward.

```
Actor.set_hotspot(Cook, { x = -18, y = -25 }, { x = 18, y = 45 })
```

## Actor.set_use_position(actor, target)

Where another actor stands to use `actor` (to talk to it, for instance), and which way it faces there, taken from `target`'s own use position: a spot, an object, or another actor. It stays put while `actor` walks around. Set it again when `actor` moves to another scene.

```
Actor.place_at(Cook, Kitchen, Kitchen.cookSpot)
Actor.set_use_position(Cook, Kitchen.counterSpot)
```

## Actor.use_position(actor)

Where another actor stands to use `actor`, and the direction it faces there, as a `{ x, y, direction }` table. An object or spot has the use position the scene's data gives it; a character has the one `Actor.set_use_position` last gave it, or its own feet until then.

```
let use = Actor.use_position(Kitchen.stove)
Actor.walk_to(Cook, { x = use.x, y = use.y }, use.direction)
```

## Actor.in_trigger(actor, trigger)

True if `actor`'s feet are inside `trigger`'s area. An actor in another scene than the trigger's is never inside it.

```
if Actor.in_trigger(Hero, Lobby.doormat):
    Actor.say_line(Guard, "Wipe your feet.")
end
```
