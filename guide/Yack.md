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
- `parrot off` stops the player's character from saying the choices it picks, and `parrot on` starts it again.
- `#` starts a comment.

A mistake in a yack, including in the Zak inside it, stops the game from starting, and the console names the file and the line.

Conditions (`[once]`, `[expression]`), code blocks (`{ ... }`), `if`, `pause` and `waitfor` aren't supported yet: a conversation that reaches one ends with an error.

## Yacks

A table with one field per yack, named after its file: `Yacks.Cook` is `Yacks/Cook.yack`. A name that isn't there is an error.

## Yack.start(actor, other, yack, label)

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
