# Input

When the player points at, clicks, or drags something, the engine asks the game's scripts what it means. It calls a few global functions the game defines: the input hooks. They get the thing under the pointer: a scene object or an actor, or an item in the [inventory](Inventory.md) row, as the same table the game gave the engine for it.

Since the same hooks get scene objects, actors and items, they must not assume their argument is an actor. A click on a scene object usually walks the player's actor over to it first; a click on an item should act right away, since an item has no position to walk to.

Some hooks are queries: the engine only wants their answer, and whatever they change is thrown away once they return, apart from what they log with `Debug.log`. The others are events, and run as the player's action.

## _create_hover_name(object)

The text to show while the pointer is over `object`, as a string, or `nil` for none. A query.

## _on_object_clicked(object)

The player clicked `object`: pressed the left button on it and let go without moving away.

## _verbs_for(object)

The rows of the verb menu that opens when the player right-clicks `object`, as an array of `{ verb, label }` tables; an empty array opens no menu. A query.

## _on_verb_chosen(object, verb)

The player picked the row for `verb` in `object`'s verb menu.

## _drag_sentence(item, target)

Asked while the player drags `item`, an inventory item, over `target`: another item, a scene object, or an actor (never `item` itself). Returns a table whose `label` is the text to show, such as `"Use key with door"`, or `nil` when dropping `item` on `target` would do nothing. A query.

## _on_item_dropped(item, target)

The player dropped `item` on `target`. Only called when `_drag_sentence(item, target)` gives a `label`.
