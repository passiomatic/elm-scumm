# Verb System

How DeloresDev's verb system works, where this engine's own verb pipeline stands, and what can be ported from Dinky into Zak (and what's blocked, and by what). This is a working design log, like the other `design/` docs, written so the work can be picked up at any point.

**Sources:** DeloresDev's own scripts in the local checkout (`~/Projects/DeloresDev/Scripts/`; there's no engine source there), mainly `Helpers/SystemHelpers.dinky`, `Helpers/VerbHelpers.dinky`, `Helpers/UIHelpers.dinky`, `Helpers/ActorHelpers.dinky`, `Defines.dinky` and `Inventory.dinky`, plus `HelpDocsHtml/` for the natives. Unless a path says otherwise, DeloresDev line references below are in `SystemHelpers.dinky` (**SH**) or `VerbHelpers.dinky` (**VH**).

## Current engine status

- **The hover text (cursor sentence) is built in Zak** (phase 1, done):
  - On every `MouseMoved`, `Main.createHoverText` calls `Input.on_hover(object)` (DeloresDev's `_create_hover_name`) in `Shared/SystemHelpers.zak` through `Engine.Callback.query`, for a room object or an inventory item alike, and shows the returned string in `hoverText`, drawn at the mouse by `Engine.Ui.HoverText.view` (DeloresDev's `createHoverText`/`positionHoverText`).
  - `Input.on_hover` follows DeloresDev's rule: no `name` → nothing; a default verb the object doesn't have, or whose `can_*` says no → nothing; `<verb>_desc` replaces the sentence; otherwise `master_verb_names[verb] + " " + name`. `name` can be a function (`get_value`).
  - `replace_object_item` (the `$NOUN1$/$NOUN2$` template filler) labels a drag's sentence (below). The old click-to-arm "Use X with" path is gone.
  - Content now carries DeloresDev's names: "door" + `verb_use_desc` "Leave the Diner"/"Enter Diner", "hot dog", "radio", "menu", "fireballs". Dave has a placeholder `verb_talk_to` until Yack.
  - The call is read-only: its returned state is dropped, except for `Debug.log*` output. An error is logged on every mouse move, on purpose.
  - `Verb.line`/`Verb.name` are gone; the labels live in `master_verb_names`. `Actor.name` isn't shown on screen anymore (the say line dropped its "Name: " prefix); SaveGame still reads it.
- **The default verb is resolved in Zak**, by `default_verb(object)` (`Shared/VerbHelpers.zak`). Hover and left-click both use it, so they always agree:
  - It uses `default_verb`, or else the first verb the object has from `registerVerbs`' chain (VH:238-261): `verb_look_at`, `verb_examine`, `verb_read`, `verb_look_at_far`, `verb_instant`, `verb_walk_to`.
  - Then it applies `_clickedDownAt`'s checks (SH:997): the object must have that verb as a function, and its `can_*` must say yes. Otherwise it returns `nil`.
  - It's resolved on every call, not stamped at definition time as `registerVerbs` does.
  - Elm names no verbs: `src/Verb.elm`, `Engine.VerbId` and `Actor.defaultVerb`/`defaultVerbOf` are gone.
- **Clicks:** `Main` hit-tests, for a room object or an inventory item alike.
  - **Timing, as in DeloresDev:** a left press on a room object, the floor or a pop-up row acts at once (`_clickedDownAt`). A left press on an inventory item waits for the release: let go where it was pressed, it's a click; moved more than 4 px first, it's a drag (`Engine.Ui.Drag`).
  - **Left-click** calls `Input.on_click(target)`, which runs `default_verb(target)`, or does nothing at all when that's `nil`: no walk and no line (SH:992-1001).
  - **Right-click** opens the verb pop-up (`Engine.Ui.VerbMenu`). Its rows come from Zak's `Input.verb_menu(object)`, asked once when it opens: the object's verbs in `master_verb_list` order that pass `can`, without `verb_use_with_list` verbs, labeled by `verb_X_text` or `master_verb_names` (real `openVerbsFor`, VH:300-376). No rows opens nothing. Clicking a row calls `Input.on_verb_chosen(target, verb)`. Any click while it's open closes it and goes nowhere else (SH:966-969).
  - The pop-up is an HTML overlay with no pointer events, hit-tested in Elm across a fixed width, in DeloresDev's own UI numbers (spacing 33, 25 px below the click, 10 px from the edges). Real rows fire on button release (press, drag, let go); ours fire on a click.
  - Both go through Zak's `exec_sentence` → `Game.on_actor_arrived` → `_call_verb`. That chain covers the walk to the use position, `MIN_USE_DIST = 5`, `verb_not_close = ["verb_look_at"]`, facing the use direction, and nothing at all when the verb is missing, as in DeloresDev, but a warning in the console, since every caller checks the verb first.
  - **Reach:** `_call_verb` plays a reach first (`_reach_for` → `actor_quick_reach`, SH:777-793 and ActorHelpers:83-120): `reach_low/med/high` from the object's `reach` field (default `REACH_MED`), for `REACH_TIME = 0.25` in its own thread, then `stand`. Skipped for `verb_no_reach` verbs, inventory items, a walking actor and `REACH_NONE` (`0` here, since Zak can't tell a `nil` field from a missing one). The reach under way is the actor's `_reach` (DeloresDev's `reach_tid`), which `actor_stop_reach` cuts short (`actorStopReach`, ActorHelpers:74-81), as the screwdriver's shock does. `_call_verb` now takes the acting actor, like the real `_callVerb(actor, …)`.
  - JSON-only objects with no `define_object` do nothing on a click, left or right (`Main.clickedOutsideMenu`).
- **Two-object verbs, by drag-and-drop** (DeloresDev's `dragInventory`, UI:204-270):
  - While an item is dragged, its icon follows the mouse, and the hover text is the label of the sentence a drop would run, asked on every move from `Inventory.on_drag(item, target)` (`Shared/InventoryHelpers.zak`), which gives the label of `_drop_sentence(item, target)` (same file). The target is another item, else the room object or actor under the mouse.
  - `_drop_sentence` tries each verb of `verb_use_with_list` in order, on the target first, then on the item. The owner needs a `can_*` that accepts the other noun (`_can_use_with`); a missing one means no. It returns `{ verb, noun1, noun2, label }`, with the owner as `noun1`, or `nil`.
  - Dropping calls `Inventory.on_drop(item, target)`, which runs that sentence through `exec_sentence`, as a new action. A drop that makes no sentence does nothing, and the current action carries on.
  - `exec_sentence` walks to whichever noun is in the room, and `Game.on_actor_arrived` checks the distance to it. `_call_verb` re-checks the pair, since things can change during the walk, and runs `noun1.verb(noun1, noun2)`.
  - Unlike DeloresDev, the sentence is found in one place only, with one rule, and nothing is remembered between two mouse moves, so there's no stale drop target.
  - **Authoring convention:** a label template fills `$NOUN1$` with the verb's owner, so it reads right only when the verb sits on its usual side: "Give to $NOUN2$" on the item, "Show $NOUN1$ the $NOUN2$" on the person.
  - First use: the camera's `verb_take_photo` (`delores/Items.zak`), a minimal port of `takePhoto`.
- **`verb_no_walk_to`** (look at far, take photo, instant, dance) doesn't walk: `exec_sentence` turns the actor toward the noun in the room (`face_toward`, TWP's `getFacingToFaceTo`, which doesn't see an object's `Actor.set_offset`) and runs the verb.
- **Gaps in the current pipeline:**
  - `_call_verb` doesn't check `can_*` yet; left-click and hover do, through `default_verb`. The name `can_<base>` was decided in `design/Engine Implementation.md`.
  - No `preverb`.
  - No per-actor `min_use_dist`/`min_talk_dist`, and no `cantReach` hook; the string "I can't reach that." is hard-coded.
  - Doors are ported as `is_door = true` (DeloresDev's `door_verbs`), see `Shared/DoorHelpers.zak`. Street exits (`verb_walk_to`) go through the same `exit_scene_from_door`.
  - The hover text isn't cleared on a room change: the last sentence stays until the mouse moves again (DeloresDev clears it through `_cancleAllHovers`).
  - No hold-to-move (holding the button on the floor keeps steering the actor) and no double-click fast walk (`_clickedDownAt`). A press on the floor already starts the walk, which is where they'd hook in.
- **Hit-testing:** `Actor.findAt` picks the frontmost hit by draw order (`zOrder`, then the higher id), and never the selected actor. That's TWP's `objsAt`/`GetByZOrder`, where a character's z-sort is its y.
- **Missing subsystems:**
  - **Inventory:** phase 1 is done (Zak-owned store, start items, icons, hover/click). Inventory-only sentences run immediately, with no walk. Picking up room objects and drag-and-drop are next; see `design/Inventory.md`.
  - **Yack** dialogues don't exist.
  - No **localization** (`TEXT`/`TR`).
  - No **audio**.
- **Engine plumbing:** `Engine.Callback.query` calls one of the game's handlers for its answer, read-only; `Engine.Callback.run` runs one as a thread, its return value ignored.

## How DeloresDev does it

### Hover text: "Look at door"

`Input.on_hover(object)` (real `_create_hover_name`, SH:831-858) is the only function that builds it:

```
if (!object?.name) → warn, return null            // no name → no hover text
if (is_function(object?[default_verb]) and (!object?[okverb] or object[okverb](null))) {
    name = getValue(object?.name)
    if (object?[default_verb+"_desc"]) name = TR(object[default_verb+"_desc"])
    else {
        local verb_name = ROOT(master_verb_names)?[default_verb]
        name = (verb_name) ? (TR(verb_name)+" "+TR(name)) : TR(name)
    }
}
```

- **`name`** is a field on the object, actor or inventory table, normally `name = TEXT(11166,"alley")`. It can also be a **function**: `getValue` (SH:43-49) calls it, e.g. a glass whose name depends on what it's filled with (`Inventory.dinky:23-26`). Scripts also reassign it at runtime. A `.wimpy` object's own `name:` key is its **id**, not its display name.
- **`<default_verb>_desc`** replaces the whole hover text, e.g. `verb_use_desc = TEXT(11171,"Enter Diner")`. **`verb_X_text`** replaces the label in the pop-up menu (`verb_use_text = "Enter"`). There are 20 such pairs in the room scripts.
- **`master_verb_names`** (VH:73-134) maps each verb id to its label (`verb_lookat` → "Look at", `verb_talkto` → "Talk to", …). It includes two-object templates like `verb_giveto` → "Give to $NOUN2$".
- **`photo_name`** is only used by the camera, never for hover text.
- `TR()` (`TranslationHelpers.dinky:122-144`) looks up translations: `TEXT(id,"x")` is just the string `"id:x"` until `TR` resolves it at display time, and a leading `^` means "don't translate".
- Hover text appears **next to the cursor** (outlined font, pop effect, a beep once per object), driven by the engine callback `_hoverObject` (SH:904-949). It's hidden for untouchable objects.

### Verb registration and defaults

- A verb is simply a table field: `VERB(x)` is `verb_x <- function(noun2=null)`. There are also optional hooks `okverb_x(noun2)` (is the verb currently valid?) and `preverb_x(noun2)` (runs first; returning `NO` cancels the verb). See `Defines.dinky:36-39`.
- **`registerVerbs(object)`** (VH:219-267) collects every `verb_*` key (except `_text`/`_desc`) into `_known_verbs`, and warns about verbs missing from `master_verb_list`. If `default_verb` is missing, it takes the first one found in this order: `verb_lookat` → `verb_examine` → `verb_read` → `verb_lookatfar` → `verb_instant` → `verb_walkto`. It warns if `default_verb` isn't a known verb. It runs from `_initObject`, `_defineActor` and friends.
- **`master_verb_list`** (VH:12-70, 57 verbs) is only the pop-up menu order.
- Actors usually use `default_verb = "verb_talkto"`.

### Clicks

- **`_clickedDownAt`** (SH:963-1015):
  - Right-click calls `openVerbsFor(object)`.
  - Left-click runs `execSentence(null, default_verb, object)`, **only if** the verb exists and `okverb(null)` passes. Otherwise **nothing happens**.
  - Clicking empty ground cancels the sentence and walks there. Double-click turns on fast walk and hold-to-move.
- **Pop-up menu** (`openVerbsFor`, VH:300-376): rows follow `master_verb_list` order, for verbs in `_known_verbs` that pass `_checkVerbValid` (`okverb` missing means valid). Two-object verbs are never listed.
- **There is no generic "I can't do that."** Invalid verbs are just never offered. The only generic reply is the per-actor `cantReach()`, "I can't reach that." (`ActorHelpers.dinky:59-63`).

### Walk, then act

- **`execSentence(actor, verb, noun1, noun2)`** (SH:680-712):
  - It stops the previous verb's thread (`actor._verb_tid`).
  - Inventory-only sentences run immediately.
  - Verbs in **`verb_no_walkto`** (VH:163-168: lookatfar, takephoto, instant, dance) turn toward the object and run immediately.
  - Otherwise it stores `actor._exec` and walks to the object's use position.
- **`_actorArrived`** (SH:637-671):
  - It checks `distance > (verb == talkto ? actor.min_talk_dist : actor.min_use_dist)`, skipping verbs in `verb_not_close = ["verb_lookat"]`. If the actor is too far it calls `actor.cantReach()`.
  - Then it faces `objectUseDir` and calls `_callVerb`.
  - The defaults are `MIN_USE_DIST = 5` and `MIN_TALK_DIST = 60` (`Defines.dinky:76-83`).
- **`_callVerb`** (SH:769-824):
  - It closes the menu and cancels any drag.
  - It plays a **reach animation** (`actorQuickReach`, `reach_low/med/high` for `REACH_TIME = 0.25`), except for verbs in `verb_no_reach` (VH:171-187). The height comes from the object's `reach` field (default `REACH_MED`).
  - It runs `preverb`, then **starts the verb as its own thread** with `this = noun1`: `actor._verb_tid <- startthread(noun1, noun1[verb], noun2)`.

### Built-in verb packages (`_initObject`, SH:126-338)

- **`door_verbs = YES`:**
  - Generated `verb_open`/`verb_close`/`verb_use` with `okverb_*` checks based on `state`.
  - `default_verb` changes with the state: open → `verb_use`, closed → `verb_open`.
  - `to_door = @Diner.MainStreetDoor` links the two doors; opening one also opens its counterpart.
  - `no_animation` for doors that have no open/closed art, plus `autoclose`, `door_sound`, `walk_forward`, and `enteredUsing()`.
- **`exitRoomFromDoor(from, to)`** (SH:1143-1171) enters the room at `to`, flips the actor's direction, and runs `to.enteredUsing()` or walks forward (default 4). With `autoclose`, it closes the door after 0.1 s.
- **`on_off_verbs`, `open_close_verbs`, `drawer_verbs`** follow the same pattern.
- Plain exits (no door art) use `VERB(walkto){ exitRoomFromDoor(this, …) }` with `default_verb = "verb_walkto"`.

### Two-object verbs: drag and drop only

- `verb_usewith_list` (VH:141-160) sets the priority order (giveto, dropin, takephoto, fill, …).
- While an inventory item is being dragged (`dragInventory`, `UIHelpers.dinky:204-270`), each verb is tried on the **target** first, then on the dragged **item**. A two-object verb **needs** an `okverb` that accepts the other noun. The owner of the verb becomes `$NOUN1$`, the other object `$NOUN2$`, filled in by `_replaceObjectItem` (VH:281-286). Dropping calls `execSentence(null, verb, noun1, noun2)`.
- `_callVerb` dispatches the same way: noun1 first, then noun2, with `this` = the object that owns the verb.

### Natives involved (engine side, not in any `.dinky`)

`objectState`, `objectTouchable`, `objectHidden`, `objectUsePos`/`objectUseDir` (and their `…2` variants), `actorUsePos`, `actorWalkTo`, `actorTurnTo`, `actorFace`, `actorStopWalking`, `actorWalkForward`, `actorPosition`, `sayLine`, `findActorObjectAt` (actors take priority, and it **never returns the selected actor**), `enterRoom`, `refreshUI`, `createTextImage`/`createButton`/`findButtonAt` (UI), `playSound`, `startthread`/`stopthread`, `distance`.

## Porting plan

### 1. Portable now: pure Zak, no engine changes

| Item | DeloresDev source | Notes |
|---|---|---|
| ~~**`registerVerbs`**: `_known_verbs`, the default-verb priority order, warnings~~ | VH:219-267 | **Done.** The priority order is `default_verb`, and `_known_verbs` is `Input.verb_menu`'s scan of `master_verb_list` (functions only), both resolved on every call. The warnings are `check_verbs`, run by `define_scene` (for each object), `define_actor` and `define_inventory`: a verb or a `can_*` guard missing from `master_verb_list`, verbs but no default, a `default_verb` not defined. "Defined twice" can't happen in a Zak table |
| **`can_*` checks** in `_call_verb` (left-click is done, through `default_verb`); a `preverb` equivalent | SH:769-824, SH:997 | `can_<base>` is already the decided name; `preverb` still needs a name |
| ~~**`verb_no_walkto`** (turn toward the object and act without walking)~~ | SH:680-712 | **Done** as `verb_no_walk_to` and `face_toward` |
| **Per-actor `min_use_dist`/`min_talk_dist`** and a **`cantReach()` hook** | `ActorHelpers.dinky:57-63`, SH:648-653 | Replaces the hard-coded string |
| ~~**`door_verbs` + `to_door` + `exit_scene_from_door`**, including `autoclose`, `walk_forward` and `entered_using`~~ | SH:132-223, SH:1143-1171 | **Done** as `is_door` / `base_door` on top of the engine's `Actor.set_state` (`Shared/DoorHelpers.zak`), sounds included |
| **`on_off_verbs`, `open_close_verbs`**, ~~`drawer_verbs`~~ | SH:225-335 | Same pattern. `drawer_verbs` is **done** as `is_drawer` / `base_drawer` (the CoronersOffice's drawers); its own `sound` isn't ported, since no drawer sets one |
| ~~**`master_verb_names`**, `verb_X_desc`, a `get_value(name)` helper~~ | VH:73-134, SH:43-49 | **Done in phase 1**, and `verb_X_text` with the pop-up |

### 2. Needs a small engine change first

| Item | What's missing | Size |
|---|---|---|
| ~~**Hover text built in Zak** (`_create_hover_name`)~~ | **Done in phase 1**, via `Engine.queryGlobal` | |
| ~~**Every verb runs in its own thread**, and a new click cancels the previous verb~~ | **Done**: a sentence runs as a thread of the actor's action, and a new one stops it (`design/Cutscene.md`) | |
| ~~**`objectTouchable`** / **`objectHidden`**~~ done | `objectTouchable` is done as `Actor.set_interactive`/`Actor.is_interactive`, with `GONE` making an object non-interactive. `objectHidden` is done as `Actor.set_visible`, TWP's name for it | Small |
| ~~**`findActorObjectAt` semantics**~~ (never the selected actor) | **Done** in `Actor.findAt`, following TWP: the frontmost hit by z-sort, not "actors first" | |
| **A failing verb loses its logs and threads** | `Engine.call` rolls back to the pre-call state on error | Needs a decision |

### 3. Blocked by a missing subsystem

| Item | Blocker |
|---|---|
| ~~**Two-object verbs**~~ (drag an item onto an object or actor, "$NOUN1$/$NOUN2$" templates) | **Done**, see "Two-object verbs, by drag-and-drop" above |
| ~~**talkto → dialogue**~~ | **Done**: a character's `verb_talk_to` starts its yack (`Yack.start`, `design/Yack.md`) |
| **Localization** (`TEXT`/`TR`, `Translations_*.tsv`) | No TSV loading. Plain strings work for now, and `TR` could start as a no-op |
| **Hover beep, door and pickup sounds** | No audio |
| **Hover text drawn next to the cursor** (outline, pop effect) | UI work. Our hover text is a fixed box in the HUD |

### 4. Don't port: likely DeloresDev bugs

- `door_trigger` is hard-coded to `quickiePalDoor.verb_open()/verb_close()` (SH:141, 144), whatever door it's attached to.
- `if ("min_use_dist" !in actor) min_use_dist <- MIN_USE_DIST` has no `actor.` prefix (`ActorHelpers.dinky:57-58`).
- The noun2 distance check in `_actorArrived` ignores `verb_not_close` (SH:661-664).
- Inventory left-click skips the OK check (`UIHelpers.dinky:159-162`); room clicks apply it (SH:997).
- The empty `verb_instant` label is truthy, so hover text gets a leading space (SH:849).
- The drawer close sound checks `this.sound` but plays `this.door_sound.close` (SH:312-313).

## Suggested order

1. ~~**Hover text from Zak**~~ **Done:** `Engine.queryGlobal` + `_create_hover_name`, `master_verb_names`, `get_value`, `verb_X_desc`. "Look at MainStreetDoor" became "Leave the Diner".
2. ~~**`registerVerbs` + `can_*`**~~ **Done** for the default verb: `default_verb` drives hover and left-click, and Elm's `Actor.defaultVerb` is gone. The pop-up is done too. Still open: `can_*` in `_call_verb`.
3. ~~**`door_verbs`/`to_door`/`exit_scene_from_door`**~~ **Done** (`is_door`, `Shared/DoorHelpers.zak`), and every verb now runs in its own thread.
4. The rest of §1 (per-actor distances, `cantReach`). `verb_no_walk_to`, the `findAt` fix and the reach animation are done.
5. ~~**Two-object verbs by drag-and-drop**~~ **Done** (2026-10-09), with the camera's take photo as the first use. Next candidates: hold-to-move and fast walk.

## Stale notes elsewhere

The "Verbs" section of `design/Engine Implementation.md` is partly out of date and should be updated when step 1 lands:

- It describes `Engine.Verb` as a closed 8-variant type. Verbs are plain strings now, and Elm names none of them (`src/Verb.elm` and `Engine.VerbId` are gone).
- It lists `Actor.use_position(actor, position, direction)` as a setter. The setter is now `set_use_position`; `use_position` is the getter.
- It refers to `_x`/`_y`. Those are now `_position`, adjusted for the anchor.
- It says the distance-gated reach check has "zero trace". It now exists in `Shared/SystemHelpers.zak`.
- It records the `verb_lookat` vs `verb_look_at` naming as open. The code settled on underscored names (`verb_look_at`).
