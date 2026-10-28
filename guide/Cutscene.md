# Cutscene

A cutscene is a scripted moment the player watches: the engine ignores the player's clicks and hides the inventory until it's over. The player can skip it with ESC, when the script says what skipping leaves behind.

For a short moment the player mustn't interrupt, with the inventory still on screen and no skipping, use `Thread.with_input_off` instead (see [Thread](Thread.md)).

## Cutscene.run(body, on_skip)

Runs `body` as a cutscene and waits until it's over. Only a thread can call it, as a statement of its own, like any wait. The cutscene lasts as long as `body`: when `body` ends, the threads it started stop too.

ESC (unless `Cutscene.set_skippable(false)`), or `Cutscene.skip()`, stops `body` and the threads it started, makes everyone stop talking, and runs `on_skip`. The cutscene then lasts as long as `on_skip`. `on_skip` puts the game where `body` would have left it: the actors where they end up, the objects in their final state. Without `on_skip` (it's optional, or `nil`), the cutscene can't be skipped.

Only one cutscene runs at a time: starting another one, or starting one during a conversation, is an error. A conversation can start inside a cutscene, and the player picks its choices as usual. Skipping the cutscene ends that conversation too.

While a cutscene runs, `Cutscene.is_running()` and `Game.is_input_off()` are true, from the first line of `body`.

```
Cutscene.run(function():
    Actor.walk_to(Hero, Kitchen.stove)
    Thread.wait_while_walking(Hero)
    Actor.play_animation(Hero, "cook")
    Thread.wait_while_animating(Hero)
    Actor.set_state(Kitchen.pan, "full")
end, function():
    Actor.place_at(Hero, Kitchen, Kitchen.stove)
    Actor.set_state(Kitchen.pan, "full")
end)
```

## Cutscene.skip()

Skips the cutscene that's running, as ESC does: stops it, makes everyone stop talking, and runs its `on_skip`. Nothing happens when no cutscene is running, when it has no `on_skip`, or when `on_skip` is already running.

Called as the last line of `body`, it runs `on_skip` whether or not the player skipped, so the cleanup that both need is written once:

```
Cutscene.run(function():
    Actor.set_costume(Hero, "HeroDancing")
    Actor.play_animation(Hero, "dance")
    Thread.wait_while_animating(Hero)
    Cutscene.skip()
end, function():
    Actor.set_costume(Hero, "Hero")
end)
```

## Cutscene.set_skippable(skippable)

Whether ESC skips the cutscene that's running. A cutscene starts skippable when it has an `on_skip`; `false` makes ESC do nothing, and `true` makes it skip again. `Cutscene.skip()` still skips either way. It's an error when no cutscene is running, so a cutscene the player must never skip says so on the first line of `body`.

Turn it off partway through when `on_skip` would only repeat what's already on screen:

```
Cutscene.run(function():
    Actor.walk_to(Hero, Office.desk)
    Thread.wait_while_walking(Hero)
    Cutscene.set_skippable(false)
    Actor.say_line(Boss, "You're late.")
    Thread.wait_while_talking(Boss)
end, function():
    Actor.place_at(Hero, Office, Office.desk)
    Actor.say_line(Boss, "You're late.")
end)
```

## Cutscene.is_running()

True while a cutscene runs, `on_skip` included.
