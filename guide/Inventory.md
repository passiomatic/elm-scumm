# Inventory

The inventory is the row of item icons at the bottom right of the screen. The engine draws it and handles the mouse on it: pointing at an item, clicking it, and dragging it onto something else. Everything else belongs to the game. The engine keeps no inventory of its own: what an item is, who carries what, how an item gets picked up or used up, and in what order the items are shown are all decided by the game's scripts.

To the engine, an inventory is a view: a function that, given an actor, says which items to show for it and with which icons. The engine asks every frame.

## What the engine needs

1. **A sprite sheet called `Inventory`**: `SpriteSheets/Inventory.json` and `SpriteSheets/Inventory.png` in the game folder, holding every item's icon as a named frame. The JSON is a [TexturePacker](https://www.codeandweb.com/texturepacker) sprite sheet, exported in its "JSON (Hash)" format: a `frames` table, keyed by frame name, each frame with its `frame`, `spriteSourceSize`, and `sourceSize`, plus a `meta` table naming the `image`.
2. **The functions `Inventory.items`, `Inventory.on_drag` and `Inventory.on_drop`** (below). The engine gives the game an empty `Inventory` table, and the game sets these functions in it:

```
Inventory.items = function(actor):
    ...
end
```

Don't replace the table itself (`const Inventory = { ... }`): that compiles, but the engine then reads the game's table instead of its own, and finds whatever's in it.

All of them are optional. A game without the sprite sheet or `Inventory.items` has no inventory row, and no error: the engine simply never asks. Without `on_drag`, no drop does anything.

Pointing at and clicking items goes through the same `Input` functions as scene objects: see [Input](Input.md).

## Inventory.items(actor)

Set by the game, called by the engine with the current actor's table (see `Actor.select`). Returns the items to show for that actor, as an array of `{ item, icon }` tables:

- `item` is the item's table: whatever the game uses for an item. The engine hands this same table back to the [`Input` functions](Input.md) when the player points at, clicks, or drags the item.
- `icon` is the name of the item's frame in the `Inventory` sprite sheet, as a string.

```
Inventory.items = function(actor):
    return Array.map(carried, function(item):
        return { item = item, icon = item.icon }
    end)
end
```

The engine calls it once per frame, as soon as an actor has been selected, so a change in what's carried shows up on the next frame, with nothing to refresh by hand.

It's a query: whatever it changes is thrown away once it returns, apart from what it logs with `Debug.log`. Keep it quick, since it runs every frame. An entry that isn't an `{ item, icon }` table with a string `icon` is skipped, and so is one whose `icon` the sprite sheet doesn't have. An error inside it is logged every frame until it's fixed, and the row stays empty meanwhile.

## Inventory.on_drag(item, target)

Asked on every mouse move while the player drags `item` over `target`: another item, a scene object, or an actor (never `item` itself). Returns the text to show, such as `"Use key with door"`, or `nil` when dropping `item` on `target` would do nothing. While it returns `nil`, letting go does nothing.

Like `items`, it's a query: whatever it changes is thrown away once it returns, apart from what it logs with `Debug.log`.

## Inventory.on_drop(item, target)

The player dropped `item` on `target`. Only called when `on_drag(item, target)` gave some text. It runs as the player's new action: whatever the player's actor was doing stops, as for a click.

```
Inventory.on_drag = function(item, target):
    if item == key and target == door:
        return "Use key with door"
    end
    return nil
end

Inventory.on_drop = function(item, target):
    Actor.walk_to(Actor.current(), target)
    Thread.wait_while_walking(Actor.current())
    Actor.set_state(target, "open")
end
```

`Inventory` is an ordinary table: the engine only reads `items`, `on_drag` and `on_drop`, so the game is free to keep its own inventory functions on it too.

## Items

An item can be any table. Items aren't actors: they have no place in a scene, and the `Actor` functions don't take them. They're whatever the game makes them, typically a table of data and verbs, much like a scene object's:

```
const Items = {
    key = {
        _key = "key",
        name = "brass key",
        icon = "key",
        verb_look_at = function(self):
            Actor.say_line(Actor.current(), "It opens something, somewhere.")
        end
    }
}
```

`Items` here is just a name the game picks for its catalogue of items; the engine never reads it.

The engine reads one field of an item itself: `_key`, which tells two items apart when the pointer moves from one to the other (for the hover sound). Give each item a different one. Without it, the engine falls back to the hover text, so two items with the same text count as the same one.

## How the row is laid out

The icons are drawn at three times their size in the sprite sheet, above the scene, in the order `Inventory.items` returns them: the first one at the bottom right of the screen, each next one to the left of it. When the next icon wouldn't fit on screen, a new row starts above. The row is always shown while it has something in it.

Over an item, the item always comes first, even with a scene object beneath it. While the player's input is off, items can't be clicked or dragged.

## A minimal inventory

The engine has no functions for picking things up or checking what the player carries: those are the game's. Here's one way to write them, for a game with one player character: an array of what it carries, and functions named after `Array`'s, kept in the `Inventory` table next to the view.

```
const carried = []

Inventory.add = function(item):
    if not Array.contains(carried, item):
        Array.push(carried, item)
    end
end

Inventory.remove = function(item):
    Array.remove(carried, item)
end

Inventory.contains = function(item):
    return Array.contains(carried, item)
end

Inventory.items = function(actor):
    return Array.map(carried, function(item):
        return { item = item, icon = item.icon }
    end)
end
```

Picking something up from a scene is two separate things: the item goes into the inventory, and the scene object it stands for goes away. They're two different tables: the item lives in the inventory, the object in its scene.

```
verb_pick_up = function(self):
    Actor.set_visible(self, false)
    Inventory.add(Items.key)
end
```

For a game where the player can switch between characters, keep one array per character instead, and have `items` return the one for the `actor` it's given.
