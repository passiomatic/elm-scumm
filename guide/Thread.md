# Thread

The engine adds a few waits to Zak's own `Thread` namespace, next to `Thread.wait_for` and `Thread.wait_while` (see Zak's [Thread](https://passiomatic.github.io/elm-zak/stdlib/Thread.html)). Each one makes the calling thread wait until the engine says an actor is done (done walking, talking, or playing an animation), or a conversation is over.

Like any wait, only a thread can call them, and only as a statement of its own (see [Threads](https://passiomatic.github.io/elm-zak/language/Threads.html)). Each waits at least until the next frame, and the engine checks on every frame after that. An actor that no longer exists ends the wait.

## Thread.wait_while_walking(actor)

Waits until `actor` isn't walking any more (see `Actor.is_walking`). A walk asked for just before has already started by the time the engine first checks.

```
Actor.walk_to(Cook, Kitchen.stove)
Thread.wait_while_walking(Cook)
Actor.say_line(Cook, "Order up!")
```

## Thread.wait_while_talking(actor = nil)

Waits until `actor` has said all its lines (see `Actor.is_talking`). Without an actor, waits until nobody is talking: no character or object has a line left to say.

```
Actor.say_line(Hero, "Hello?")
Thread.wait_while_talking(Hero)

# Don't talk over anyone.
Thread.wait_while_talking()
Actor.say_line(Cook, "Order up!")
```

## Thread.wait_while_animating(actor)

Waits until `actor` isn't animating any more (see `Actor.is_animating`): until a one-off animation is over. A looping one never ends on its own, so neither does the wait.

```
Actor.set_state(Kitchen.toaster, "pop")
Thread.wait_while_animating(Kitchen.toaster)
```

## Thread.wait_while_yacking()

Waits until the conversation that's running is over (see `Yack.start`).

```
Yack.start(Hero, Cook, Yacks.Cook)
Thread.wait_while_yacking()
```

## Thread.with_input_off(body)

Runs `body` with the player's input off, and waits until it's done: for a short moment the player mustn't interrupt, such as turning a valve. The engine ignores the player's clicks on the scene and the inventory, but leaves the inventory on screen, and the player can't skip it. Input stays off while any thread `body` started is still running. For a longer scripted moment the player can skip, see [Cutscene](Cutscene.md).

```
Thread.with_input_off(function():
    Actor.play_animation(Hero, "turn_valve")
    Thread.wait_while_animating(Hero)
    Actor.say_line(Hero, "That should do it.")
end)
```
