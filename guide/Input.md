# Input

When the player points at or clicks something, the engine asks the game's scripts what it means. The engine gives the game an empty `Input` table, and the game sets these functions in it:

```
Input.on_click = function(object):
    ...
end
```

Don't replace the table itself (`const Input = { ... }`): that compiles, but the engine then reads the game's table instead of its own, and finds whatever's in it.

Dragging an inventory item goes to the game's `Inventory` table instead: see [Inventory](Inventory.md#inventoryon_dragitem-target).

All of them get the thing under the pointer: a scene object, an actor, or an item in the [inventory](Inventory.md) row, as the same table the game gave the engine for it. Since they get all three, they must not assume their argument is an actor. A click on a scene object usually walks the player's actor over to it first; a click on an item should act right away, since an item has no position to walk to.

All of them are optional: a game that doesn't set one gets nothing for it. Without `on_hover`, no hover text; without `on_click`, a left click does nothing; without `verb_menu`, a right click opens no menu.

Some are queries: the engine only wants their answer, and whatever they change is thrown away once they return, apart from what they log with `Debug.log`. The others are events, and run as the player's new action: whatever the player's actor was doing stops.

## Input.on_hover(object)

The text to show while the pointer is over `object`, as a string, or `nil` for none. Asked on every mouse move. A query.

## Input.on_click(object)

The player clicked `object`: pressed the left button on it and let go without moving away. An event.

## Input.verb_menu(object)

The rows of the verb menu that opens when the player right-clicks `object`, as an array of `{ verb, label }` tables; an empty array opens no menu. `label` is what the row shows, and `verb` is handed back to `on_verb_chosen` when the player picks the row. A query.

## Input.on_verb_chosen(object, verb)

The player picked the row for `verb` in `object`'s verb menu. An event.

```
Input.on_hover = function(object):
    return String.format("Look at %s", [object.name])
end

Input.on_click = function(object):
    Actor.walk_to(Actor.current(), object)
    Thread.wait_while_walking(Actor.current())
    Actor.say_line(Actor.current(), "Nice.")
    return nil
end

Input.verb_menu = function(object):
    return [{ verb = "look", label = "Look at" }, { verb = "push", label = "Push" }]
end

Input.on_verb_chosen = function(object, verb):
    if verb == "push":
        Actor.say_line(Actor.current(), "It won't move.")
    end
    return nil
end
```

`Input` is an ordinary table: the engine only reads these four functions, so the game is free to keep its own input functions on it too.
