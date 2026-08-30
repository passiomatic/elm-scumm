# Dinky findings

Research notes comparing Zak's design against **Dinky**, the Squirrel-derived scripting language used by a real, shipped game — "Delores: A Thimbleweed Park mini-adventure" (Terrible Toybox / DeloresDev engine). The goal: sanity-check Zak's design decisions against how a real adventure game's scripts actually use their language, not just what the grammar allows in theory.

Sources:
- `design/Dinky Grammar.md` — reverse-engineered EBNF grammar for Dinky.
- `design/DeloresDev Engine Overview.md` — high-level Delores engine data model (rooms, actors, art pipeline, dialogue).
- The real shipped source at `/Users/andrea.peltrin/Projects/DeloresDev/Scripts/` (`Rooms/*.dinky`, `Helpers/*.dinky`, `Defines/*.dinky`) — actually read and grepped for this analysis, not inferred from the grammar doc alone.

Zak's state at the time of this analysis: see `design/Zak Language Reference.md`. In summary — statement/expression split; `let`/assignment/if-else/while/return only (no `for`, no `foreach`, no `switch`); types String/Number(Float-only)/Bool/Nil/List/Record/Function; only Records are a reference/mutable-identity type (heap-backed); Lists are a plain immutable value (no index assignment, no in-place push/append); no comments syntax at all; no `?.`/null-safe access; no `++`/`--`; no compound assignment; no ternary; no coroutines/threads; no macro/preprocessor layer.

## Question 1: Is Zak's "lists are immutable plain values" decision still reasonable?

**Finding: no — this should be treated as reopened, not settled.** Real Dinky code relies pervasively on arrays as reference types mutated in place, and the idiom that breaks hardest against Zak's current design is "fetch a list out of a record, hand it to a helper function, mutate it there, expect the owner to see the change" — with **no write-back anywhere in the source**.

### The core evidence: `InventoryHelpers.dinky:62-112`

```dinky
function getInventory(actor) {
    if (actor?._key == null) return null
    if (GLOBAL(inventory)?[actor._key] == null) {
        GLOBAL(inventory)[actor._key] <- []
    }
    return GLOBAL(inventory)[actor._key]      // returns the SAME array object
}

function _addInventory(object, actor) {
    local inventory = getInventory(actor)     // aliases the stored array
    ...
    arrayappend(inventory, object)            // mutates it in place
    return YES                                // no write-back to GLOBAL(inventory)!
}

function removeInventory(object, actor=null) {
    ...
    local inventory = getInventory(actor)
    ...
    arrayfindremove(inventory, object)        // mutates in place, no write-back
    refreshInventory(actor)
    return YES
}
```

`getInventory` never writes anything back into `GLOBAL(inventory)[actor._key]` after the mutating calls — it works *only* because Squirrel arrays are references. This is the idiomatic add/remove-inventory-item path for the entire game, not a one-off.

### Frequency counts (`Scripts/` tree)

- `arrayappend(...)`: 19 call sites, **all called as bare statements**, never as `x = arrayappend(x, y)`.
- `arrayfindremove`/`arrayremovefirst`/`arrayremovelast`/`arrayresize`/`arrayshuffle`/`arrayfilter` combined: 24 occurrences.
- Direct index assignment (`arr[i] = ...`): only 2 occurrences (a swap), but real, and exactly the case Zak has no story for at all.
- Explicit defensive `clone(...)`: only **2** occurrences total — meaning the *default* assumption everywhere in this codebase is "arrays alias," and `clone` is reached for only in the rare case a copy is actually wanted.

### More examples

`Rooms/Note.dinky:103-233` (shuffle-and-select bookkeeping):
```dinky
local t = possible_stories[i]
possible_stories[i] = possible_stories[i+1]
possible_stories[i+1] = t
```
plus `arrayappend(possible_stories, key)`, `arrayfindremove(active_photos_taken, for_story)` followed by `arrayappend(active_photos_taken, for_story)` — again bare statements mutating a local pulled out of a room record.

`Helpers/VerbHelpers.dinky:220-237` builds up a verb list the same way (`arrayappend(known_verbs, key)` in a loop), then stashes the accumulated array directly as a field: `object._known_verbs <- known_verbs`.

### Implication for Zak

The reference manual's own suggested idiom, `Taylor.inventory = list_append(Taylor.inventory, key)`, is a real, viable replacement **only** at the single call site that owns the record field directly. It does **not** translate for the `getInventory`-style indirection pattern — that would need every intermediate function to explicitly thread the list back out and every caller to reassign it, restructuring code that in Dinky needed zero such threading. Given `arrayappend`/`arrayfindremove`/`arrayremovefirst` are the *default* array idiom (not an edge case) and `clone()` for an explicit copy is rare, this is a real ergonomic/porting cost, not a corner case.

**Open decision, not yet made:** either (a) explicitly accept this as a known tradeoff (push copy/threading discipline onto every call site that wants shared mutation) and document it as a deliberate cost, or (b) reconsider giving lists reference identity the way records already have it. The previous wording in the reference manual ("this is a deliberate design decision") should no longer be treated as closed — it was made without this evidence.

## Question 2: Frequently-used Dinky constructs Zak has no equivalent for

Ranked by real frequency across the shipped game's `Scripts/` tree.

| Construct | Frequency | Verdict |
|---|---|---|
| Comments (`//` line, `/* */` block) | 918 line-comments, 60 block-comments | **Zero in Zak — highest-priority gap, table stakes** |
| Null-safe access `?.` | 223 occurrences | **Very common** |
| Threads/coroutines (`script`, `startthread`, `breaktime`, `breakwhile*`) | `script` decls: 29; `startthread`: 67; `breaktime`: 166; `breakwhile*`: ~110 | **Very common — Zak has ruled this out entirely** |
| `@expr` bare-thunk lambda (lazy/deferred value) | 186 occurrences | **Very common — see door-linking note below** |
| `@{}` / `@(){}` closures | 67 + 45 = 112 occurrences | **Very common** (Zak already has closures/functions — this is a literal-shorthand gap, not a semantics gap) |
| `SAY`/`TEXT` localization convention | `SAY(`: 891, `TEXT(`: 598 | Ubiquitous, but a stdlib/string convention (`"id:fallback text"`), not a grammar feature |
| Ternary `?:` | ~66+ (conservative, excludes `SAY`/`TEXT` lines) | **Common** |
| `in` / `!in` membership testing (not originally asked about — flagged as a real gap found during the survey) | dozens of confirmed real uses | **Common — no Zak equivalent at all today** |
| `foreach` | 29 occurrences | **Common** |
| Range-`for` (`for (local i = 0..N)`) | 18 occurrences | **Common** |
| C-style `for(;;)` | 24 occurrences | **Common** |
| Null-safe `?[...]` | 43 occurrences | Common |
| Compound assignment (`+=`/`-=`/`*=`/`/=`) | 65 occurrences | Moderate |
| `++` | 39 occurrences | Moderate |
| `--` | 2 occurrences | Rare — skippable on its own |
| Table-literal method members (`function name() {...}` inside a `{...}` literal) | 293 total `function` decls, 136 of them inside `{}` literals | **No actual gap** — Zak's existing `field = function(self): ... end` record syntax already covers this; the only difference is Dinky's implicit `this` vs. Zak's explicit `self` parameter |
| Multi-var `local a, b` with no per-var initializer | 2 occurrences (`Helpers/Helpers.dinky:67`, `Helpers/DustHelpers.dinky:52`) | **Rare — skippable** |

### The `@expr` lazy thunk and the door-linking problem

This directly confirms a working solution to a problem already flagged elsewhere in this project (`Notes.md:13-22`: "we probably don't have a tilemap attr anymore so we need to search exit thru all the maps. Pretty horrible!"). `to_door = @Room.doorName` is used in essentially every room with a door (20+ occurrences):

```dinky
// Rooms/Bathroom.dinky:105
to_door = @QuickiePalOutside.bathroomDoor
// Rooms/CityHall.dinky:78
to_door = @SheriffsOffice.cityHallDoor
```

The consuming side confirms it's genuinely lazy — stored as a zero-arg thunk, *called* at door-use time, well after every room has loaded (`Helpers/SystemHelpers.dinky:166,219`):

```dinky
local to_door = is_function(this?.to_door) ? this?.to_door() : null
...
if (this?.to_door) exitRoomFromDoor(this, to_door())
```

This solves the "room B doesn't exist yet when room A's file loads" ordering problem outright. The same thunk form is also reused for "recompute this field every time it's read" values, e.g. `Inventory.dinky:22`: `icon = @filled_with?"glass_with_water":"glass"` — one construct, two uses.

### Threads/coroutines

Confirmed structurally important, not just for cutscenes — used for basic idle behavior too:

```dinky
// Helpers/ActorHelpers.dinky:131-139
script watchBlink(actor) {
    actorHideLayer(actor, "blink")
    do {
        breaktime(3.0,4.0)
        actorShowLayer(actor, "blink")
        breaktime(0.25)
        actorHideLayer(actor, "blink")
    }
}
```

```dinky
// Rooms/Bathroom.dinky:240-250
script useToilet() {
    if (toilet.inUse) { sayLine(SAY(11493,"It's in use.")); return }
    toilet.inUse = YES
    inputOff(@{ actorWalkTo(selectedActor, toiletHandle); breakwhilewalking(selectedActor) })
    playAnimation(selectedActor, "reach_med")
    breaktime(0.1)
    ...
}
```

Zak has explicitly ruled coroutines/threads out of scope. That's a legitimate call, but with 350+ combined call sites across `startthread`/`breaktime`/`breakwhile*`/`script`, an author coming from this idiom will need *some* sequencing primitive (even a simplified one — an async/await-flavored function, or a scripted-event queue) or every timed sequence has to be hand-rolled as an explicit state machine.

### `SAY`/`TEXT` localization

~1500 combined occurrences, but structurally this is a stdlib convention over a plain string (`"id:fallback text"`, split on the first `:` at runtime), not a grammar feature — lower design risk than the raw count suggests.

## Summary: what's worth acting on

1. **List mutability** (Question 1) — genuinely reopened, needs a real decision, not just a documented tradeoff assumed to be low-risk.
2. **Comments** — zero design risk, the single biggest raw-frequency gap, worth doing regardless of anything else here.
3. **`@expr` lazy thunks** — a validated answer to the existing open door-linking problem.
4. **Null-safe access, `in`/`!in`, ternary, `foreach`/`for`** — all common enough to be worth real design attention.
5. **Threads/coroutines** — common and structurally significant, but Zak has already made a deliberate scope call here; worth revisiting only if timed/sequenced behavior turns out to be unworkable without it.
6. **Compound assignment, `++`** — moderate frequency, cheap wins if wanted.
7. **Table-literal methods, multi-var `local`, `--`** — no action needed; either already covered or too rare to matter.
