# Game

The engine gives the game a `Game` table. It holds `Game.time()`, `Game.is_input_off()` and `Game.save()`, and the game sets its handlers in it: the functions the engine calls when something happens in the world, such as a scene being entered, an actor arriving or a conversation starting.

```
Game.on_entered_scene = function(scene):
    Debug.log("Now in %s", scene._key)
    return nil
end
```

Every handler is optional: one the game doesn't set is never called, and that's not an error. Each one runs as a thread, so it can wait (see [Threads](https://passiomatic.github.io/elm-zak/language/Threads.html)), and its return value is ignored.

Set the handlers one by one, as above. Don't replace the table itself (`const Game = { ... }`): that compiles, but it throws away `Game.time` along with the engine's table.

## Game.time()

The seconds the game has been running: the same clock `Thread.wait_for` counts, so a time read now plus 10 is reached on the same frame a `Thread.wait_for(10)` started now ends. It starts at 0 with a new game, and a saved game brings it back.

```
Diner.leave_at = Game.time() + 30

if Game.time() > Diner.leave_at:
    Actor.say_line(Cook, "Closing time!")
end
```

## Game.is_input_off()

True while the player's input is off: during a cutscene (see [Cutscene](Cutscene.md)) or a conversation (see [Yack](Yack.md)), while a `Thread.with_input_off` block runs, and while the player's actor isn't in the scene on screen (see `Scene.show`). The engine ignores the player's clicks on the scene and the inventory then. For what the game does on its own, such as an idle animation, that shouldn't play in the middle of a scripted moment.

```
if not Game.is_input_off():
    Actor.play_animation(Hero, "shift_weight")
end
```

## Game.save()

Saves the game, as a checkpoint. The browser keeps one saved game, and loads it the next time the page opens; with none, a new game starts. It returns at once, and the engine takes the save as soon as nothing holds the player's input: not during a cutscene, a conversation or a `Thread.with_input_off` block. So it can be called in the middle of a scripted moment, and the save has everything the moment did.

A save keeps the engine's state and everything reachable from the scripts' public globals. A name that starts with `_` at the top of a file, a table's `_` fields (but `_key`), a running thread, and what only a closure sees start afresh on a load.

```
if Note.is_active_story(story):
    Actor.say_line(actor, "That's a good shot!")
    Game.save()
end
```

## Game.on_entered_scene(scene)

A scene has been entered (see `Scene.enter_from` and `Scene.show`), right after the scene's own `enter` started. For what the game does on every scene change, whatever the scene, such as starting its music. It runs as a thread the scene owns, so it stops when the scene is left, and so does what it starts.

```
Game.on_entered_scene = function(scene):
    if "music" in scene:
        Sound.play(scene.music)
    end
    return nil
end
```

## Game.on_exited_scene(scene)

A scene has been left, right after the scene's own `exit` ran. It runs as one of the scene's threads, and those stop right after it, so it can't wait: it stops at its first wait, without an error (a known issue).

## Game.on_actor_entered(actor)

A character has entered the current scene: for each character in a scene when it's entered, after `Game.on_entered_scene`, and for one put into the current scene from elsewhere (see `Actor.place_at`). Scene objects don't enter. It runs as a thread the scene owns, so what it starts stops when the scene is left, and starts again on the next entry.

```
Game.on_actor_entered = function(actor):
    Thread.start(function():
        while true:
            Thread.wait_for(Random.number(3.0, 4.0))
            Actor.show_layer(actor, "blink")
            Thread.wait_for(0.25)
            Actor.hide_layer(actor, "blink")
        end
        return nil
    end)
    return nil
end
```

## Game.on_actor_arrived(actor)

An actor's walk has ended (see `Actor.walk_to`), for any actor, on every walk: a walk to where the actor already stands ends on the next frame. It runs as part of that actor's action, so for the player's actor, the player's next click stops it.

```
Game.on_actor_arrived = function(actor):
    if actor == Hero and Actor.in_trigger(Hero, Kitchen.doorway):
        Actor.say_line(Hero, "Something smells good.")
    end
    return nil
end
```

## Game.on_animation_triggered(actor, name)

An animation of an actor in the current scene has reached a frame that carries the trigger `name` (set on the frame in the actor's costume), such as `"step"` on each footfall of a walk. It runs as a thread the current scene owns.

```
Game.on_animation_triggered = function(actor, name):
    if name == "step":
        Sound.play_at(Sounds.footstep, actor)
    end
    return nil
end
```

## Game.on_yack_started(actor, other)

A conversation has started (see `Yack.start`), between `actor`, the player's side, and `other`. It runs as a thread of the conversation, which waits for it before its first line, so it's where the two turn to each other.

```
Game.on_yack_started = function(actor, other):
    Actor.face(actor, RIGHT)
    Actor.face(other, LEFT)
    return nil
end
```

## Game.on_yack_ended(actor, other)

A conversation has ended, by reaching its end or by `Yack.stop`. It runs as a thread the current scene owns.

```
Game.on_yack_ended = function(actor, other):
    Actor.face(other, FRONT)
    return nil
end
```
