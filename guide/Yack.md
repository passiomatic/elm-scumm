# Yack

A yack is a conversation, written as a `.yack` file in the game's `Yacks` folder: the lines the characters say, and the menus of choices the player picks from. The engine loads every yack when the game starts, and a script starts one with `Yack.start`.

## Yack files

A `.yack` file is a screenplay. Labels mark places to jump to; under them come the lines, and the menu of choices:

```
=== start ===
Hero: "Hi Cook."
Cook: "Hello there."

1 "What's cooking?" -> menu
2 "Bye!" -> exit

=== menu ===
Cook: "Hot dogs. Always hot dogs."
-> exit
```

- `=== name ===` is a label. A conversation starts at `start`, unless `Yack.start` names another one, and carries on into the next label when a label's lines run out.
- `Speaker: text` makes `Speaker` say `text`. Both are Zak expressions, so the text can be `String.format(...)` too. A line waits for everyone to stop talking before it starts.
- `1 text -> label` is a choice in slot 1 of the menu (slots 1 to 9). The menu shows at the next label, or at the end of the file, with the first choice of each slot. Picking one, with a click or its number key, has the player's character say it, then jumps to its label.
- `-> label` jumps to a label; `-> exit` ends the conversation.
- `{ ... }` runs Zak statements, on one line or several. The conversation waits until they're done, so they can walk an actor somewhere and wait for it (see [Thread](Thread.md)). They start right away, without waiting for a line still being said. A thread they start stops when the conversation ends; start one that must keep going with `Scene.start_thread`.
- `pause 0.5` waits that many seconds.
- `waitfor Cook` waits until `Cook` stops walking and talking.
- `if`, `else if`, `else` and `end` play some lines or skip them, as in Zak. The condition is a Zak expression, or `once` on its own: the first time only. An `if` can hold choices.
- `parrot off` stops the player's character from saying the choices it picks, and `parrot on` starts it again.
- `#` starts a comment.

A mistake in a yack, including in the Zak inside it, stops the game from starting, and the console names the file and the line. An error while a conversation runs ends it, except in a `{ }` block after its first wait: the console shows that one without the file's name, and the conversation carries on.

```
=== water ===
Cook: "Coming right up."
{
    Actor.walk_to(Cook, Kitchen.sink)
    Thread.wait_while_walking(Cook)
    Inventory.add(Items.glass)
}
if Kitchen.visits > 1:
    Cook: "Thirsty again?"
end
pause 0.5
-> exit
```

## Conditions

A line can end with conditions, each in `[ ]`. It's skipped unless they're all true, checked left to right, stopping at the first that isn't. A choice whose conditions aren't true isn't in the menu.

```
Cook: "Back again?" [Kitchen.visits > 1]
1 "Can I have the recipe?" -> recipe [Inventory.contains(Items.pen)] [not Cook.busy]
```

A condition is a Zak expression that gives `true` or `false`; anything else ends the conversation with an error, so write `[count != 0]`, not `[count]`.

These three remember what the player has seen. They're the player's own, so a conversation with another character as the player's side starts afresh:

- `[once]`: the line runs only the first time. On a choice, until the player picks it.
- `[showonce]`: a choice that's in the menu only the first time the menu shows it.
- `[temponce]`: as `[showonce]`, but only for this conversation: it's back in the next one.

`[showonce]` and `[temponce]` only go on choices.

## Yacks

A table with one field per yack, named after its file: `Yacks.Cook` is `Yacks/Cook.yack`. A name that isn't there is an error.

## Yack.start(actor, other, yack, label="start")

Starts the conversation `yack` between `actor`, the player's side, and `other`, from `label`, or from `start` without one. It doesn't wait for the conversation to end: wait with `Thread.wait_while_yacking()`. While the conversation runs, the inventory is hidden and the player's clicks on the scene do nothing; only the menu takes them.

The game's `Game.on_yack_started(actor, other)` runs first, and the conversation waits for it. Starting a conversation while one is running is an error.

```
Yack.start(Hero, Cook, Yacks.Cook)
Thread.wait_while_yacking()
Actor.say_line(Hero, "Nice guy.")

Yack.start(Hero, Cook, Yacks.Cook, "menu")
```

## Yack.stop()

Ends the conversation that's running, if one is. The game's `Game.on_yack_ended(actor, other)` runs.

```
Yack.stop()
```
