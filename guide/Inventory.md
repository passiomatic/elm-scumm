# Inventory

The engine draws the inventory and handles the mouse on it: the row of item icons at the bottom right of the screen, pointing at an item, clicking it, and dragging it onto something else. Everything else belongs to the game. The engine keeps no inventory of its own: what an item is, who carries what, how an item gets picked up or used up, and in what order the items are shown are all decided by the game's scripts. The engine asks the scripts what to show every frame.

## What the engine needs

The absolute minimum is two things:

1. **A sprite sheet called `Inventory`**: `SpriteSheets/Inventory.json` and `SpriteSheets/Inventory.png` in the game folder, holding every item's icon as a named frame. The JSON is a sprite sheet in the usual "JSON hash" layout: a `frames` table, keyed by frame name, each frame with its `frame`, `spriteSourceSize`, and `sourceSize`, plus a `meta` table naming the `image`. A game without this sheet has no inventory row at all, and the engine never asks for one.
2. **A global function `_inventory_view()`**, which tells the engine what to show (below).

That's enough to show items. To let the player click and drag them, the game's input hooks have to accept items as well as scene objects: see [Clicking, pointing at, and dragging items](#clicking-pointing-at-and-dragging-items).

## _inventory_view()

Defined by the game, called by the engine. Returns the items to show, as an array of `{ item, icon }` tables:

- `item` is the item's table: whatever the game uses for an item. The engine hands this same table back to the input hooks when the player points at, clicks, or drags the item.
- `icon` is the name of the item's frame in the `Inventory` sprite sheet, as a string.

The engine calls it once per frame, as soon as an actor has been selected (see `Actor.select`), so a change in what's carried shows up on the next frame, with nothing to refresh by hand. Usually it returns what the current actor (`Actor.current()`) carries, but that's the game's choice.

It's a query: whatever it changes is thrown away once it returns, apart from what it logs with `Debug.log`. Keep it quick, since it runs every frame. An entry that isn't an `{ item, icon }` table with a string `icon` is skipped, and so is one whose `icon` the sprite sheet doesn't have. An error inside it is logged every frame until it's fixed, and the row stays empty meanwhile.

```
let _inventory_view = function():
    return Array.map(carried, function(item):
        return { item = item, icon = item.icon }
    end)
end
```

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
            return nil
        end
    }
}
```

The engine reads one field itself: `_key`, which tells two items apart when the pointer moves from one to the other (for the hover sound). Give each item a different one. Without it, the engine falls back to the hover text, so two items with the same text count as the same one.

## How the row is laid out

The icons are drawn at three times their size in the sprite sheet, above the scene, in the order `_inventory_view` returns them: the first one at the bottom right of the screen, each next one to the left of it. When the next icon wouldn't fit on screen, a new row starts above. The row is always shown while it has something in it.

## Clicking, pointing at, and dragging items

When the player points at, clicks, or drags an item, the engine calls the same global hooks it calls for a scene object, with the item's table in place of the object's. Over an item, the item always comes first, even with a scene object beneath it. While the player's input is off, items can't be clicked or dragged.

Since the same hooks get both scene objects and items, they must not assume their argument is an actor. A click on a scene object usually walks the player's actor over to it first; a click on an item should act right away, since an item has no position to walk to.

### _create_hover_name(object)

The text to show while the pointer is over `object`, as a string, or `nil` for none. A query, like `_inventory_view`.

### _on_object_clicked(object)

The player clicked `object`: pressed the left button on it and let go without moving away.

### _verbs_for(object)

The rows of the verb menu that opens when the player right-clicks `object`, as an array of `{ verb, label }` tables; an empty array opens no menu. A query.

### _on_verb_chosen(object, verb)

The player picked the row for `verb` in `object`'s verb menu.

### _drag_sentence(item, target)

Asked while the player drags `item` over `target`: another item, a scene object, or an actor (never `item` itself). Returns a table whose `label` is the text to show, such as `"Use key with door"`, or `nil` when dropping `item` on `target` would do nothing. A query.

### _on_item_dropped(item, target)

The player dropped `item` on `target`. Only called when `_drag_sentence(item, target)` gives a `label`.

## A minimal inventory

A whole inventory for a game with one player character: an array of what it carries, picking up, dropping, and the view.

```
const carried = []

let pick_up = function(item):
    if not Array.contains(carried, item):
        Array.push(carried, item)
    end
    return nil
end

let drop = function(item):
    Array.remove(carried, item)
    return nil
end

let has = function(item):
    return Array.contains(carried, item)
end

let _inventory_view = function():
    return Array.map(carried, function(item):
        return { item = item, icon = item.icon }
    end)
end
```

Picking something up from a scene is two separate things: the item goes into the inventory, and the scene object it stands for goes away. They're two different tables: the item lives in the inventory, the object in its scene.

```
verb_pick_up = function(self):
    Actor.set_visible(self, false)
    pick_up(Items.key)
    return nil
end
```

For a game where the player can switch between characters, keep one array per character instead, and have `_inventory_view` return the one for `Actor.current()`.
