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
| `initial_state` | an object | The state it starts in (see [Defining a scene](Scene.md#defining-a-scene)). |
| `trigger_enter`, `trigger_leave` | a trigger | Called when the player's actor walks in or out (see [Triggers](Scene.md#triggers)). |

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

An object doesn't face any way. Its animations are its states, one each, by name, in the scene's data file. It starts on `"default"`, or on its `initial_state` (see [Defining a scene](Scene.md#defining-a-scene)). `Actor.set_state` puts it in another state, and plays that state's animation: once, or looping when the data file marks it `"loop": 1`, like a fire. Its third argument, `instant`, is `false` when left out. With `true`, the object shows the animation's last frame at once, without playing it: a door that's already open when the scene is entered.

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

A character always faces one of four ways: `"Front"`, `"Back"`, `"Left"` or `"Right"`. A new one faces right. `Actor.face` turns it at once, and `Actor.facing` returns the way it faces. Objects have no facing: they're drawn as their art is.

Most turns happen on their own:

- A walk turns the character toward each stretch of its path as it sets off along it: back or front for a stretch steeper than 60 degrees, left or right for any other.
- A walk to an object or a spot ends facing the way its use position says, and a walk to another actor ends facing that actor. A walk to a position ends facing the way the character walked, unless `Actor.walk_to` is given a direction for the end.
- `Actor.place` at an object or a spot turns the character the same way; at a bare position, it's left facing as it was.
- `Scene.enter_from` brings the player's actor in through a door facing away from it, into the scene.

The facing picks the animation (see [Animation](#animation)): facing back, `"stand"` shows `stand_back`. The engine looks the animation up again on every frame, so a turn shows at once, even halfway through a walk or a gesture.

### Locking the facing

Some art must show one direction whatever the character does: a cook behind a counter, always facing the customers, or someone on a ladder, back to the camera while going up and down. `Actor.lock_facing` shows the character that way, walking included, until `Actor.unlock_facing`.

```
Actor.lock_facing(Cook, "Front")
Actor.walk_to(Cook, { x = 240, y = 130 })   # walks sideways, still facing front
Thread.wait_while_walking(Cook)
Actor.unlock_facing(Cook)                   # now facing the way it walked
```

Under the lock, the character still turns as it would: walks and `Actor.face` change the way it really faces, which shows again once it's unlocked. While the lock is on, `Actor.facing` returns the locked direction, the one on screen.

### Turning toward something

There's no engine function to turn one actor toward another. A game writes one from `Actor.position` and `Actor.face`. This one turns the actor sideways when the other is more to the side than above or below it, and to the front or the back otherwise:

```
face_toward = fn(actor, other):
    let from = Actor.position(actor)
    let to = Actor.position(other)
    let dx = to.x - from.x
    let dy = to.y - from.y
    if Math.abs(dy) > Math.abs(dx):
        if dy < 0:
            Actor.face(actor, "Back")
        else:
            Actor.face(actor, "Front")
        end
    else:
        if dx > 0:
            Actor.face(actor, "Right")
        else:
            Actor.face(actor, "Left")
        end
    end
end
```

Delores's port turns the player's actor this way before a verb that's done without walking, such as taking a photo of something across the scene, and turns both characters toward each other when a conversation starts.

## Placing actors in scenes

A new character is in the game but in no scene: it isn't drawn and can't be clicked anywhere until something puts it in one. `Actor.place` does, in any scene, the current one or another: at a position, where its feet go, or at the use position of an object, a spot or another character, facing its use direction. Placing a character in a scene takes it out of the one it was in, and stops any walk under way. `Actor.remove` takes it out of every scene, and `Actor.in_scene` asks where it is:

```
Actor.place(Cook, Kitchen, Kitchen.stove)

if Actor.in_scene(Cook, Kitchen):
    Actor.remove(Cook)   # off duty: in no scene until placed again
end
```

A character stays in its scene while the player is elsewhere, so a game usually places its characters once, when a new game starts, and moves them as the story asks.

### The player's actor

`Actor.select` picks the character the player controls: the one who walks where the player clicks and uses the verbs. `Scene.enter_from` takes that character through a door into the door's scene, and puts the scene on screen. The game enters its first scene this way, once it has selected someone:

```
Actor.select(Hero)
Scene.enter_from(Kitchen.backDoor)
```

`Actor.place` never changes the scene on screen, even for the player's actor: placed in another scene, the player's actor just vanishes from this one.

### Entering the current scene

Each time a scene goes on screen, the engine calls `Game.on_actor_entered(actor)` for every character in it, and calls it again for a character placed into it from elsewhere while it's on screen. That's where a game starts what a character does while it can be seen: blinking, idle animations (see [What a game adds](#what-a-game-adds)). It runs as one of the scene's threads, so whatever it starts stops when the scene is left, and starts again on the next entry. Moving a character within the scene isn't entering it.

### Use positions

An actor's use position is where another actor stands to use it, and the way it faces there. Walking to an actor, or placing one at it, goes to its use position (see [Facing](#facing)), and `Actor.use_position` returns it.

- An object's comes from the scene's data.
- A spot is a use position of its own: the spot's position, facing the way the scene's data gives it.
- A character has none until `Actor.set_use_position` gives it one, copied from a spot, an object or another character that has one. It's a fixed place, which doesn't follow the character around: set it again when the character moves. Without one, an actor walking to the character stops a little short of it, facing it.

```
Actor.place(Cook, Kitchen, Kitchen.stove)
Actor.set_use_position(Cook, Kitchen.counterSpot)   # customers talk to him from the counter
```

### Drawing order

Within a scene, the engine draws characters by how low their feet are: lower on screen, closer to the camera, so a character walking down passes in front of one standing farther up. An object's place comes from its `zOrder` in the scene's data, counted in pixels up from the scene's bottom edge: a character whose feet are below that line is drawn in front of the object, one whose feet are above it is drawn behind. A counter with a `zOrder` of 40 hides the legs of a cook standing behind it, 50 pixels up, and is hidden by a customer standing in front of it, 30 pixels up.

## Walking

Only characters walk. `Actor.walk_to` sends one to a position, where its feet end up, or to an object, a spot or another character, where it ends at that one's use position, or a little short of a character that has none (see [Use positions](#use-positions)). The character plays its `walk` animation over and over on the way, and `stand` once it gets there; which way it faces along the way and at the end is in [Facing](#facing). `Actor.walk_forward` is a shorter way to say "this many pixels straight ahead".

A character walks at the `walk_speed` on its table, in scene pixels per second, or at 86 without one. The engine reads it when a walk starts, so changing it doesn't affect a walk already under way. A new walk replaces the one under way, from wherever the character is, and `Actor.stop_walking` stops it on the spot, back to `stand`.

### Walkboxes

The scene's walkboxes, drawn in its data, are its floor. A walk follows them around whatever's in the way, and a walk to a point off the floor ends at the closest point the character can reach. Walkboxes that don't touch each other make separate floors, like the two sides of a counter, and a character only ever walks on the one it stands on: sent beyond the counter, it stops on its own side. `Actor.closest_reachable_point` tells where a walk would end before starting it.

`Actor.ignore_walkboxes` frees a character from the floor for good: it walks in a straight line to wherever it's sent, through walls too, which suits a ghost or a bird. In a scene with no walkboxes at all, every character walks that way.

### Waiting for a walk

`Actor.walk_to` returns at once, with the character just setting off. A script that needs the character there first waits for it with `Thread.wait_while_walking`, which is how a cutscene moves its actors one beat at a time:

```
Actor.walk_to(Cook, Kitchen.stove)
Thread.wait_while_walking(Cook)
Actor.play_animation(Cook, "stir", true)
```

When nobody's waiting on the walk, the game still learns of its end: the engine calls `Game.on_actor_arrived(actor)` whenever a walk ends where it was going, for any character. A walk stopped with `Actor.stop_walking`, or replaced by another, never arrives. Delores's port uses it to carry out the verb the player chose once the player's actor has walked up to the object.

Walking also crosses triggers, but only for the player's actor: the engine runs a trigger's `trigger_enter` handler when that actor's feet step into it, and its `trigger_leave` handler when they step out (see [Triggers](Scene.md#triggers)).

### The player's walks

A click on the floor is the engine's own: the player's actor walks to the point clicked, and whatever it was doing stops. A click on something else goes to the game (see [Input](Input.md)), which usually walks the player's actor there too, with `Actor.walk_to`. A double click makes the walk the first click started go a little over twice as fast, until the character arrives or is stopped. Only the speed changes: the walk animation plays at its usual pace.

## Talking

Only characters talk. `Actor.say_line` puts a line on screen, centered just above the top of the character's hotspot, in the `talk_color` from its table, or in white without one. A long line wraps at three quarters of the screen's width, and a line near an edge moves in to stay on screen. While the line is up, the character moves its mouth (see [Talking heads](#talking-heads)).

A line stays up for 2.2 seconds, plus 40 milliseconds for each character in it. That's at the normal text speed: the player can pick a slower or faster one in the options, which makes every line last up to twice as long, or as little as a quarter as long. The player can also cut lines short with the `.` key, which moves every character in the scene on screen on to its next line.

Given several lines, `Actor.say_line` has the character say them one after the other, each for its own time. A new call replaces whatever the character was saying, the lines still to come included, and it doesn't wait for anything: it returns at once, with the first line just put up. So two calls in a row show only the second line. To say more than one thing, give all the lines to one call; to have two characters take turns, wait for each one to finish with `Thread.wait_while_talking`:

```
Actor.say_line(Cook, "What'll it be?", "We're out of pie.")
Thread.wait_while_talking(Cook)

Actor.say_line(Hero, "No pie?")
Thread.wait_while_talking(Hero)
Actor.say_line(Cook, "Not since Tuesday.")
```

`Thread.wait_while_talking()`, with no character, waits until nobody is talking, so a line doesn't start over someone else's. `Actor.is_talking` asks the same without waiting. `Actor.shut_up()` stops every character at once, mid-line, with the lines still to come; skipping a cutscene does the same.

### Conversations

A conversation, with its menus of choices for the player, is a yack: a screenplay in a file of its own, which `Yack.start` plays (see [Yack](Yack.md)). Its lines are put up and timed like `Actor.say_line`'s, and the `.` key skips them the same way. The game hears when a conversation starts and when it ends, with `Game.on_yack_started` and `Game.on_yack_ended`; Delores's port uses the first to turn the two characters toward each other (see [Turning toward something](#turning-toward-something)).

## Clicking

What the player points at is an actor's hotspot, a rectangle around it. An object's hotspot comes from the scene's data. A character has none until the game gives it one with `Actor.set_hotspot`, so a new character can't be pointed at; Delores's port gives every character the same hotspot in its own `define_actor` helper. The two corners are relative to the actor's position, the center of a character's frame or an object's own position, with `y` growing downward, so the hotspot follows the actor as it walks, and moves with it when `Actor.set_offset` shifts it:

```
Actor.set_hotspot(Cook, { x = -18, y = -25 }, { x = 18, y = 45 })
```

Not every actor under the pointer counts. A hidden actor (`Actor.hide`) can't be clicked, and neither can one that isn't interactive (`Actor.set_interactive`), though it's still drawn: a knife on the table that there's nothing more to do with. Setting an object's state to `"gone"` turns it non-interactive on its own, and `Actor.set_interactive` turns it back on. Hiding an actor leaves it interactive or not as it was, so showing it again brings it back as it was. The actors on a scene layer a script has hidden don't count either. Props, spots and triggers are never clicked, and neither is the player's own actor: a click on it goes through to whatever is behind it.

When hotspots overlap, the actor drawn in front wins, by the same order as the drawing (see [Drawing order](#drawing-order)): a character standing in front of a counter is clicked rather than the counter. An object on a layer that scrolls at its own speed is found where its art is on screen. A script can ask the same question with `Scene.actor_at`, which finds what the pointer would at a given point.

### What a click does

What a click means is up to the game. The engine handles only a click on the floor, which walks the player's actor there (see [Walking](#walking)). On an actor, it asks the game's `Input` handlers, giving each the actor's own table: `Input.on_hover` for the hover text while the pointer is over it, `Input.on_click` for a left click, and `Input.verb_menu` for the verbs a right click offers (see [Input](Input.md)). An inventory item dropped on an actor goes to `Inventory.on_drag` and `Inventory.on_drop` instead (see [Inventory](Inventory.md#inventoryon_dragitem-target)). While input is off, during a cutscene, a conversation or a `Thread.with_input_off` block, clicks do nothing.

In a debug build, the `d` key draws every actor's hotspot with its name, spots and triggers included, which is the quickest way to check a hotspot set by hand.
