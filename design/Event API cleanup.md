# Event API cleanup: what the engine calls in the game

The engine calls into the game's Zak code through callbacks (`Engine.Callback`): handlers the game sets in the engine's `Game`, `Input` and `Inventory` tables, and hooks in a scene's or a trigger's own table. The cleanup this page tracked is done. Each callback, and how the engine calls it, is in the guide (`guide/Game.md`, `Input.md`, `Inventory.md` and `Scene.md`); how it got there is in the git history.

A new callback goes where its kind is. A `Game` handler is a world event the game reacts to game-wide, with no one scene, actor or trigger it belongs to, named in the past tense (`on_entered_scene`, `on_actor_arrived`). `Input` and `Inventory` are the contracts of one part of the interface, which a game with other widgets would replace as a whole. Something that happens to one scene or trigger is a hook in its own table, with no `on_` prefix (`enter`, `trigger_enter`).

## Open

- **`exit` and `Game.on_exited_scene` end silently at their first wait.** Tracked in `design/Unimplemented.md`, "An `exit` that waits ends silently".
- **A per-scene `actor_enter`**, as TWP's `room.actorEnter(actor)` before its global `actorEnter`, if a scene needs one.
- **A guide page, "what a new game must provide".** The guide documents every callback but the two the engine calls at the start, `boot()` and `new_game()`. Then Maniac Mansion is ported to the finished API.
