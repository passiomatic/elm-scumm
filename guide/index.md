# Elm SCUMM integration guide

Elm SCUMM is an engine for point-and-click adventure games, running in the browser. The engine draws the scenes, walks the characters, plays the sounds, and handles the player's clicks; the game itself (its characters, its scenes, its puzzles) is written as scripts in [Zak](https://passiomatic.github.io/elm-zak/), a small scripting language built for it.

This guide is for writing a game on top of the engine. It assumes you know Zak itself: for the language and its standard library (`Array`, `String`, `Thread`, and the rest), see the [Zak language reference](https://passiomatic.github.io/elm-zak/).

## Engine API

The functions the engine gives game scripts, besides Zak's own standard library, and what it expects from the scripts in return:

- [Game](Game.md) — the game's time, and the handlers the engine calls when something happens: a scene entered or left, an actor arriving, an animation frame, a conversation starting or ending
- Actor — characters and scene objects:
    - [Defining and using actors](Actor.md): characters and objects, costumes, animation, facing, placing, walking, talking, and what the player can click
    - [Actor function reference](ActorReference.md): every `Actor` function
- Scene — the places of the game:
    - [Defining and using scenes](Scene.md): data files and scripts, entering and leaving, close-ups, layers and the camera, walkboxes, lights, triggers, scene threads, screen effects, and what a save keeps
    - [Scene function reference](SceneReference.md): every `Scene` function
- [Thread](Thread.md) — the waits the engine adds to Zak's `Thread`: until an actor stops walking, talking, or animating, or a conversation ends; and turning the player's input off
- [Yack](Yack.md) — conversations: `.yack` files, and starting and stopping them
- [Cutscene](Cutscene.md) — scripted moments the player watches, and can skip with ESC
- [Inventory](Inventory.md) — what the engine needs from a game to show its items and drag them: `Inventory.items`, `on_drag` and `on_drop`
- [Input](Input.md) — what the engine calls when the player points at or clicks a scene object, an actor, or an item: `Input.on_hover`, `on_click`, `verb_menu` and `on_verb_chosen`
- [Fonts](Fonts.md) — the game's fonts, in `Fonts/fonts.css`, and which ones the interface uses
