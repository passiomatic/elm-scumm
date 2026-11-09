# Inventory

How DeloresDev's inventory works, what this engine has decided to port, and where the work stands. This is a working design log, like the other `design/` docs.

**Sources:** DeloresDev's scripts in the local checkout (`~/Projects/DeloresDev/Scripts/`, with no engine source): mainly `Helpers/InventoryHelpers.dinky` (**IH**), `Helpers/UIHelpers.dinky` (**UI**), `Inventory.dinky`, `Helpers/SystemHelpers.dinky` (**SH**), plus `SpriteSheets/Inventory.*`. There's also a screenshot of the real game's inventory (shared in the session that started this work).

## Current status (phases 1 to 3 done)

| Piece | Where |
|---|---|
| Item store, per actor | `Shared/InventoryHelpers.zak`: `const inventory` (actor `_key` → array of item tables; public, so a saved game keeps it), `define_inventory` (which marks the item `is_inventory`: DeloresDev's `_is_inventory`, renamed since a save doesn't keep `_` fields), `get_inventory`/`set_inventory`, `in_inventory`, `pickup_object`, `remove_inventory` |
| Items | `Delores/Items.zak`: `const Items = { assignment, camera, photo, glass, thimbleconPoster, letter, stamps, bottle, nickel, ransomeCandy, jailKey, screwdriver, fortranBook, strangeDevice, specksOfDust }`, with DeloresDev's names and icons. The glass's icon and name follow what it holds (`get_value`). The specks of dust (`Delores/Dust.zak`) set theirs as they're counted (`add_dust`) `photo` is a template: each shot adds a clone of it (`design/Stories.md`) |
| Start items | The opening (`Delores/Boot.zak`'s `start_opening`, DeloresDev's `doOpening`) gives the assignment; the camera is in the Nickel's file cabinet. A debug scenario picks up both at boot. `DEBUG_SCENARIO = "Photograph Ransome Poster"` also gives the full glass, as DeloresDev's debug scenario does, since its real source, Sandy's dialogue, isn't ported |
| Engine view of the inventory | Main.elm `refreshInventory`: calls the game's `Inventory.items(actor)` for the current actor **every frame** (read-only, like the hover text), through `Engine.queryField`. The engine gives the game an empty `Inventory` table (`Engine.Natives.Game`); no `Inventory.items` in it means no row and no error |
| Layout / hit-test / drawing | `src/Engine/Ui/Inventory.elm` (`layout`, `hitTest`, `entities`), in **screen pixels**. An icon's hit box is at least 16 px each way (ours: DeloresDev's 16 px is a minimum width in the row), so the 1×1 `speck_of_dust_1` can be pointed at |
| Sprite drawing | `src/Engine/Sprite.elm` (`toEntity`), shared with actors |
| Art | `Delores/SpriteSheets/Inventory.json`/`.png`, DeloresDev's own sheet copied as is |
| Hover / click | Hover shows the same `Input.on_hover(object)` text as room objects. Left-click (on the release) runs the default verb, right-click opens the verb pop-up (shared with room objects, `design/Verb System.md`). Inventory-only sentences run **immediately, with no walk** (`exec_sentence`'s inventory branch) |
| Drag-and-drop | `src/Engine/Ui/Drag.elm` (press, drag, release) and `Main` (the dragged icon, the label, the drop); `Inventory.on_drag`/`on_drop` in `Shared/InventoryHelpers.zak`, over `_drop_sentence`, in the same file. See "Two-object verbs" in `design/Verb System.md` |

Removed from Elm: the `$Inventory` pseudo-room (`Engine.inventoryId`/`Engine.inventory`), `ActorPickUp`, `Hud.nextItemPosition`, and the `armedUseWith` click-to-arm "Use X with" path. The HUD-rect hit-test is also gone. It compared a screen-fixed rect against *room* coordinates, which silently blocked hover and clicks on room objects in a strip near the bottom of the screen.

## How DeloresDev does it

### Items and ownership
- **An item is a plain script table**: `DEFINE_INVENTORY` → `_defineInventory(name, table)` (IH:26-38) sets `_key` and `_is_inventory`, and requires `icon`. All items are fields of an "Inventory" pseudo-room (`Inventory.dinky`), so scripts use `Inventory.bottle`.
- **Items are separate from room objects.** Picking up a room object means `pickupObject(Inventory.bottle)` **plus** `objectState(this, "gone")` on the room object (`AStreet.dinky:279-282`). The caller is responsible for the room side (IH:117-119).
- **Ownership is per actor**: `GLOBAL(inventory)` maps `actor._key` → array (IH:9). The functions are `getInventory`/`setInventory` (IH:62-73), `inInventory` (identity membership, IH:50-54), `pickupObject` (IH:123-157, with an optional `silent`) and `removeInventory` (IH:105-112).
- **The UI only ever shows the selected actor's items.** Giving works through verbs (`verb_giveto` on the item, `verb_takefrom` on the actor); items never move into an NPC's inventory.
- `icon` and `name` can be **functions**. For example, the glass's icon depends on what it's filled with, and the dust item's name and icon change with a counter. Photos are clones of one template item.
- **Not saved.** The inventory is in memory only.

### UI (`expandInventory`, UI:91-192)
- A bare row of icons at **3×**, with no panel and no slots. It's anchored **bottom-right** (`INVENTORY_OFFSET` = 50 px above the bottom) and **grows leftward** in pickup order, so the first item is rightmost.
- Spacing is `(10, 70)` (`Settings.dinky:45`), with a 16 px minimum width. It wraps upward into new rows.
- The `i` key toggles it with a 0.25 s animation. Picking something up while it's hidden shows a brief slide-in peek. It's hidden during dialogues and close-ups.
- Buttons (`createButton`):
  - ENTER shows the hover text and a wiggle;
  - UP with the right button opens the verb menu;
  - UP with the left button runs `execSentence(null, default_verb, item)`;
  - DRAG starts `dragInventory`, and DROP runs the matched sentence.
- **Two-object verbs work only by drag-and-drop** (`dragInventory`, UI:204-270):
  - drop targets are another item (`findButtonAt`) or a room object/actor (`findActorObjectAt`);
  - verbs are tried in `verb_usewith_list` order, on the target first, then on the item, and each needs a `can_*` accepting the other noun;
  - the label comes from the verb's `$NOUN1$/$NOUN2$` template.
- Sounds: pickup, open and close.

## Decisions for this engine

1. **Items are Zak tables**, not engine actors. The engine only sees `{ item, icon }` pairs.
2. **Two-object verbs use drag-and-drop**, as in DeloresDev (phase 3).
3. **Always shown** for now; the `i` toggle and slide-in are deferred.
4. **The engine asks Zak every frame** (`Inventory.items(actor)`), instead of DeloresDev's hand-called `refreshInventory()`. A pickup, removal or icon change can't leave the row stale, and content never needs to call a refresh.
5. **WebGL sprites in screen pixels**, not an HTML overlay. The scene's mouse handlers use `offsetPos` relative to the wrapper, and HTML children would change the event target. The physical canvas is 720 px tall in every room (180×4, 240×3), which matches DeloresDev's 1280×720 UI space, so its 3× scale gives the same icon size. The icons are lit plain white: the room's ambient light doesn't apply to the UI. They're drawn above the room and below `SceneFx`, so transitions cover them.
6. **Names:** DeloresDev's own, underscored (`pickup_object`, `in_inventory`, `define_inventory`). What the engine reads are `Inventory.items`, `on_drag` and `on_drop`, fields the game sets in the `Inventory` table the engine gives it, not underscored globals. The item catalogue is `Items` (`Items.bottle`), not DeloresDev's `Inventory`, which read as if the item were already carried.

## Phases

1. ~~**Store, start items, rendering, hover/click**, the dead-zone fix, and removal of the Elm leftovers.~~ **Done.**
2. ~~**Picking up room objects**~~ **Done:**
   - the MainStreet ↔ AStreet doors, and untouchable when gone (`Actor.set_state(obj, "gone")`);
   - the right-click verb pop-up: it's the only way to reach `verb_pick_up`, since the bottle's default verb is look at;
   - the reach animation (`_reach_for` in `_call_verb`, see `design/Verb System.md`);
   - `Items.bottle` and AStreet's `bottle` (`reach = REACH_LOW`, `verb_pick_up` → `pickup_object(Items.bottle)` plus `"gone"`).
   - Not yet played through end to end: Delores can't walk to the bottle's end of AStreet (see the known issue below).
3. ~~**Drag-and-drop:**~~ **Done** (2026-10-09): mouse down/drag/up input and a port of `dragInventory`, without the stale drop target and with one `can_*` rule for drags and their dispatch, dropping onto an item or a room object/actor. First use: the camera's `verb_take_photo`, a minimal `takePhoto` (walk up to the subject, the `take_photo_*` animations, the film count). Not yet: the photo item it adds, the "already took a photo" check, stories, the flash and the sound.

Later: the `i` toggle and slide-in, with their open and close sounds. Pickups play their sound since the sound work's phase 6 (`design/Sounds.md`), silent at boot.

## Don't port: likely DeloresDev bugs

- `setdelegate(this, base_inventory)` in `_defineInventory` sets the delegate on the wrong table (IH:32).
- No duplicate check in `_addInventory` (IH:82). Ours skips duplicates.
- A **stale drop target**: moving straight from a valid target onto an adjacent invalid one and dropping runs the sentence against the first, because the drag state is only reset when there's no target at all (UI:261-268).
- Drag requires a `can_*`, while click dispatch doesn't (UI:231,240 vs SH:801).
- Emptying the inventory leaves stale icons on screen (UI:95-99).
- The wrap check uses the item just placed, not the next one (UI:137). `Engine.Ui.Inventory.layout` checks the next icon's width.
- Inventory left-click skips the OK check that room clicks apply (UI:159-162); see `design/Verb System.md`.

## Known issues found along the way

- **AStreet: Delores can't get past room x ≈ 2090.** There the main walkbox polygon pinches to almost a point, (2084,168)/(2090,170), where the bookstore ramp branches off; right of it the walkway is only 4 px tall (y 170-174). Clicks beyond it leave her in place or walk her back left, so the bottle (x 2504) can't be reached in play yet. The data is DeloresDev's own, so it's a pathfinding/walkbox bug here, not a content one; found while checking phase 2, not caused by it.

- **Fixed: `Thread.wait_while_talking` right after `Actor.say_line` returned immediately.** The line is only an effect, applied on the next frame, so the stamped `_is_talking` flag was still false. `say_line` now sets `_is_talking` itself when it queues a line (`expectLiveState` in `src/Engine/Actor.elm`), and the walking natives do the same for `_is_walking`. The camera's `verb_check` and Diner's `menu` keep saying both lines in one call.
