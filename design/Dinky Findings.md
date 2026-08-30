# Dinky findings

Research notes comparing Zak's design against **Dinky**, the Squirrel-derived scripting language used by a real, shipped game — "Delores: A Thimbleweed Park mini-adventure" (Terrible Toybox / DeloresDev engine). The goal: sanity-check Zak's design decisions against how a real adventure game's scripts actually use their language, not just what the grammar allows in theory.

Sources:
- `design/Dinky Grammar.md` — reverse-engineered EBNF grammar for Dinky.
- `design/DeloresDev Engine Overview.md` — high-level Delores engine data model (rooms, actors, art pipeline, dialogue).
- The real shipped source at `/Users/andrea.peltrin/Projects/DeloresDev/Scripts/` (`Rooms/*.dinky`, `Helpers/*.dinky`, `Defines/*.dinky`) — actually read and grepped for this analysis, not inferred from the grammar doc alone.

Zak's state at the time of this analysis: see `design/Zak Language Reference.md`. In summary — statement/expression split; `let`/assignment/if-else/while/return only (no `for`, no `foreach`, no `switch`); types String/Number(Float-only)/Bool/Nil/List/Record/Function; only Records are a reference/mutable-identity type (heap-backed); Lists are a plain immutable value (no index assignment, no in-place push/append); no comments syntax at all; no `?.`/null-safe access; no `++`/`--`; no compound assignment; no ternary; no coroutines/threads; no macro/preprocessor layer.

**This document has been revised** to run every recommendation through the reference manual's **Design goals** (added after the first draft of this analysis): prefer a built-in function over a new operator/exotic syntax; avoid surprising behavior, following widely-used-language convention where one exists; avoid operator proliferation, since a non-obvious operator's documentation/mental-overhead cost usually outweighs the keystrokes it saves; avoid inventing special syntax to cover an obscure corner case. Raw frequency in the shipped Dinky source is still the evidence base, but frequency alone no longer decides the verdict — a common construct that fails the design goals is flagged as such rather than waved through, and a construct expressible today without any new syntax is called out as "no gap" even where Dinky's own syntax for it is heavily used.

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

### Reading this against the design goals

This isn't a syntax question, so goals 1/3/4 (prefer a function, avoid new operators, avoid corner-case syntax) don't bear on it directly — but **goal 2, avoid surprising behavior by following widely-used-language convention, cuts hard toward reference semantics.** Python, JS, Lua, Ruby, and Squirrel itself all give their equivalent-of-List reference identity; "lists copy on assignment" is the surprising choice among that set, not the safe one. That's a reversal from how the original reference-manual wording framed it (as the safe, unsurprising option relative to Python's own behavior) — this survey shows Python was actually the outlier being cited backwards.

**Open decision, not yet made — but the design goals now weigh toward (b):** either (a) explicitly accept the current behavior as a known tradeoff (push copy/threading discipline onto every call site that wants shared mutation) and document it as a deliberate, documented cost, or (b) give the type reference identity the way records already do — mechanically cheap, since the interpreter's heap-backed `VRecord` cell machinery already exists and `VArray` (renamed from `VList` — see the `Array` rename note below) could reuse it directly. The previous wording in the reference manual ("this is a deliberate design decision") should no longer be treated as closed — it was made without this evidence, and design goal 2 as now written argues against it. This is still the user's call to make, since it's a semantics change to an already-implemented type, not a pure addition.

### Proposed `Array` API (draft — renamed from `List`, still depends on the reference-identity decision above)

**Renamed `List` → `Array`.** Matches what real Dinky/Squirrel code already calls this type, and matches the name of the Elm module now backing it (see below) — no naming mismatch left on either side. Everywhere below uses `Array`; treat every earlier `List.*` reference in this document as superseded by the `Array.*` name here.

**Why Elm's `Array` module, not `List`, as the model.** Dinky's real usage is index-heavy — `arrayinsertbefore`/`arrayinsertafter` by index, `arrayremoveindex` by index, and direct index assignment (the swap idiom in `Rooms/Note.dinky:103-233`). Elm's `List` has *no* indexed operations at all — no `get`, no `set`, no insert/remove-by-index; you'd hand-roll index-walking, O(n), every time. Elm's `Array` module is built for exactly this shape (tree-backed, O(log n) indexed get/set) and — critically — already has a pure indexed-write function, `set : Int -> a -> Array a -> Array a`, that closes a gap the earlier `List`-only draft didn't even have an answer for: **Zak currently has no way to read or write a list by index at all**, not even read-only (confirmed: `design/Zak Language Reference.md`'s Lists section has no subscript syntax of any kind). Elm's real exported surface, pulled directly from `elm/core`'s `src/Array.elm` rather than assumed from memory:

```
empty, isEmpty, length, initialize, repeat, fromList,
get, set, push, toList, toIndexedList,
foldr, foldl, filter, map, indexedMap, append, slice
```

`fromList`/`toList`/`toIndexedList` exist to bridge Elm's *two* separate sequence types — irrelevant here, since Zak collapses to one `Array` type with nothing to convert to/from, so they're dropped rather than mirrored. Everything else Elm's `Array` module doesn't have (`member`, `sort`/`sortBy`, `reverse`, `sum`, `product`, `all`, `any`, `maximum`, `minimum`, `take`, `drop`, `concat`, `range`, `filterMap`) still falls back to `List`'s naming/order, same as the original draft — Elm keeps those off `Array` on purpose (they're naturally list-shaped), but Zak has only the one type, so it borrows the vocabulary regardless of which Elm module happens to define it.

**Tier 1 — mirrored from Elm's real `Array` module (pure, returns a new array):**

| Zak | Elm signature mirrored | Dinky's closest analog | Note |
|---|---|---|---|
| `Array.empty()` | `empty` | `array()` | |
| `Array.is_empty(array)` | `isEmpty` | — | |
| `Array.length(array)` | `length` | `sizeof(array)` | |
| `Array.initialize(n, fn)` | `initialize : Int -> (Int -> a) -> Array a` | — | |
| `Array.repeat(n, value)` | `repeat : Int -> a -> Array a` | `array(size, value)` | |
| `Array.get(index, array)` | `get : Int -> Array a -> Maybe a` | — (Dinky reads via `arr[i]`/`arr?[i]` subscript syntax, not a function) | `Maybe` → `Nil` out of bounds, same convention as `head`/`tail`; closes Zak's current total lack of index-read |
| `Array.set(index, value, array)` | `set : Int -> a -> Array a -> Array a` | — (Dinky writes via `arr[i] = val` subscript-assignment syntax) | pure — returns a new array; this is the *functional* answer to the swap idiom, per design goal 1 (function over new subscript-assignment syntax) |
| `Array.push(value, array)` | `push : a -> Array a -> Array a` | `arrayappend` (mutating) — **naming collision, see below** | pure — adds one value, returns a new array |
| `Array.append(array_a, array_b)` | `append : Array a -> Array a -> Array a` | `arrayextend` | splice elements — this is what used to collide with Dinky's `arrayappend`; no longer does, since the mutating single-value case has moved to a different name below |
| `Array.slice(start, end, array)` | `slice : Int -> Int -> Array a -> Array a` | — | no Dinky evidence for this one; included because Elm's own module has it and it's a natural byproduct of the merge, not because frequency demands it |
| `Array.map(fn, array)` / `Array.indexed_map(fn, array)` | `map`/`indexedMap` | `arrayapply` (name is misleading — see Squirrel note below) | |
| `Array.filter(predicate, array)` | `filter` | `arrayfilter` (already documented as non-mutating) | |
| `Array.foldl(fn, initial, array)` / `Array.foldr(...)` | same | — | kept as `foldl`/`foldr` verbatim — single tokens in Elm, no camelCase boundary to snake_case |

**Tier 2 — Elm's `Array` module doesn't have these; fall back to `List`'s name/order (pure):**

| Zak | Elm name mirrored | Dinky's closest analog | Note |
|---|---|---|---|
| `Array.reverse(array)` | `reverse` | — | |
| `Array.member(value, array)` | `member` (value first) | `arrayfind` (returns index, not bool) | |
| `Array.head(array)` / `Array.tail(array)` | `head`/`tail` | `arrayfirst` / — | `Maybe` → `Nil` on empty |
| `Array.take(n, array)` / `Array.drop(n, array)` | `take`/`drop` | — | |
| `Array.singleton(value)` | `singleton` | `array(1, value)` | |
| `Array.range(lo, hi)` | `range` | — | |
| `Array.filter_map(fn, array)` | `filterMap` | — | |
| `Array.concat(array_of_arrays)` | `concat` | — | |
| `Array.all(predicate, array)` / `Array.any(predicate, array)` | same | — | |
| `Array.maximum(array)` / `Array.minimum(array)` | same | — | `Maybe` → `Nil` on empty |
| `Array.sum(array)` / `Array.product(array)` | same | — | |
| `Array.sort(array)` / `Array.sort_by(fn, array)` | `sort`/`sortBy` | `arraysort(array, keyFunc)` — Dinky's key-func form *is* `sort_by`, not `sortWith` | |

Deferred, not because they fail the design goals but because a prerequisite type is missing: `partition`/`unzip` (need tuples, which Zak doesn't have), `sortWith` (needs an `Order` type — `sort_by` already covers the real need and matches Dinky's own convention, so this isn't worth adding just for parity).

**Tier 3 — Dinky-only, no Elm precedent at all (in-place mutation). This tier only makes sense if `Array` gets reference identity, and it's the actual mechanism that makes that decision meaningful:** giving `Array` heap identity is not by itself enough to reproduce the `getInventory` idiom from Question 1 — reassigning a local variable to a pure function's return value never writes through an intermediate function boundary, in any language. The idiom only works in Dinky because `arrayappend` mutates the underlying heap object directly. So Tier 3 is where that capability actually has to live; Tiers 1–2 staying pure (even on a reference-identity `Array`) is deliberate, matching Elm exactly for everything Elm already defines.

Return-value convention here is borrowed directly from **Squirrel's own array API** (`doc/source/reference/language/builtin_functions.rst`, [official Squirrel repo](https://github.com/albertodemichelis/squirrel)), which Dinky is derived from but didn't fully carry over. Squirrel's array is a first-class object with methods, and every mutator's return value is explicitly documented under one consistent rule: **bulk mutators return the array itself** (`append`, `push`, `extend`, `insert`, `resize`, `sort`, `reverse` all return `this`, enabling chaining), while **removal returns the removed element** (`pop()`, `remove(idx)`). Dinky reimplemented these as free functions and the "returns itself" convention got lost for most of them — real usage in the shipped scripts never captures it — but the two cases that *were* captured (`arrayremovelast`'s return used as a pop, `arrayshuffle`'s return chained after `clone(...)`) are each individually consistent with Squirrel's original rule:

| Zak | Dinky source | Returns | Semantics |
|---|---|---|---|
| `Array.push_mut(array, value)` | `arrayappend` | the array itself | in-place, single value to end |
| `Array.push_front_mut(array, value)` | `arrayprepend` | the array itself | in-place, single value to front |
| `Array.insert_at_mut(array, index, value)` | `arrayinsertbefore`/`arrayinsertafter` | the array itself | in-place |
| `Array.set_at_mut(array, index, value)` | `arr[i] = val` subscript-assignment | the array itself | in-place — the mutating counterpart to Tier 1's pure `set`, closing the swap-idiom gap without new subscript-assignment syntax; no Squirrel precedent (indexed assignment is a language operator there, not a method), so this row is a new call, not a mirrored one |
| `Array.remove_at_mut(array, index)` | `arrayremoveindex` | **the removed element** (`Nil` if out of bounds) | in-place |
| `Array.remove_value_mut(array, value)` | `arrayfindremove` | **the removed element** (`Nil` if not found) | in-place, first match only |
| `Array.shuffle_mut(array)` | `arrayshuffle` | the array itself | in-place |

This settles the earlier open question about `remove_at`/`remove_value`'s return value directly from Squirrel's `remove(idx)` precedent, and gives `shuffle_mut` a documented reason to return the array (matching the real `arrayshuffle(clone(x))` chaining idiom) rather than that idiom being a one-off.

Dropped rather than mirrored: `arrayadd` (add-if-absent — a two-liner over `member`+`push_mut`, not worth a dedicated function per design goal 3), `arrayresize`/`arrayremovefirst`/`arrayremovelast`/`arraycount` (all cheaply expressible via the functions above plus `length`/`take`/`drop` — leaving them out is goal-3/goal-4 compliant, not a gap). Also not carried over: Squirrel's own `slice`/`reduce` have no Dinky equivalent at all (gaps in Dinky's reimplementation, not in Squirrel), and Squirrel's `apply()` (mutating, replace-in-place) is a genuinely different operation from what Dinky's `arrayapply` actually does (which behaves like Squirrel's non-mutating `map()`, per Dinky's own docs) — a real naming/semantics mismatch inherited from the port, not something to reproduce in Zak's `Array.map`.

**Things not yet decided, flagged rather than baked in silently:**

1. **The `_mut` suffix is a new naming convention, not mirrored from anywhere.** Neither Elm, Dinky, nor Squirrel marks mutation in the function name itself (Squirrel doesn't need to — `arr.push(val)` is unambiguously a method call on the receiver; Elm doesn't need to — nothing ever mutates). Zak is in the unusual position of wanting *both* a pure and an in-place version of the same core operation (`push` vs `push_mut`) because it's trying to match Elm's purity **and** Dinky's mutation idiom at once — that collision is inherent to the "marry both APIs" goal itself, not a sign either half is wrong. `_mut` is proposed here because it's a well-known convention from other ecosystems (Rust's `_mut`, OCaml's primed names, etc.) and — as a bonus — it fully resolves the earlier `append`/`arrayappend` naming collision for free, since the mutating operation is no longer competing for the `push`/`append` names at all. Still, it's a genuinely new pattern for `design/Zak Built-in Functions.md` to adopt, not something already implied by an existing precedent, and worth a deliberate yes.
2. **Argument order splits down the middle of the namespace.** Tiers 1–2 put the function/value/predicate/index *before* the array (`Array.map(fn, array)`, `Array.get(index, array)`), because that's Elm's real signature. Tier 3 puts the array first (`Array.push_mut(array, value)`), since there's no Elm order to match and "subject first" reads more naturally for an in-place operation — and matches Squirrel's own method-call order too (`arr.push(val)`, receiver first, is structurally the same as `Array.push_mut(array, val)`). Same namespace, two conventions — deliberate, but worth a conscious yes rather than shipping it unremarked.

## Question 2: Frequently-used Dinky constructs Zak has no equivalent for

Ranked by real frequency across the shipped game's `Scripts/` tree. The **Design-goal read** column applies the reference manual's Design goals (built-in function over new syntax; no surprises relative to convention; no operator proliferation; no syntax for corner cases) — frequency alone no longer sets the verdict.

| Construct | Frequency | Design-goal read | Verdict |
|---|---|---|---|
| Comments (`//` line, `/* */` block) | 918 line-comments, 60 block-comments | Clean pass on every goal — not an operator, matches every widely-used language, and there is no function-based substitute for "text the parser ignores." | **Highest-priority gap, table stakes — add as-is** |
| Threads/coroutines (`script`, `startthread`, `breaktime`, `breakwhile*`) | `script`: 29; `startthread`: 67; `breaktime`: 166; `breakwhile*`: ~110 | Goal 1 (prefer a built-in function/engine hook over new control-flow syntax) directly reinforces the existing scope call: if a sequencing primitive is ever needed, it should be an engine-provided function/API, not new language grammar. | **Common, but Zak has already made the right call under these goals — revisit only as a built-in, never as syntax** |
| `@expr` bare-thunk lambda (lazy/deferred value) | 186 occurrences | Fails goal 1 and goal 4 as new `@` syntax — but it doesn't need to be new syntax at all. It's sugar for "a zero-arg function value, called later," which Zak already expresses: `to_door = function(): return Room.doorName end`, called as `to_door()`. | **No new syntax needed — solved today by documenting the idiom** (see below) |
| `@{}` / `@(){}` closures | 67 + 45 = 112 occurrences | Fails goal 4 outright: this is a literal-shorthand for something Zak's `function(...): ... end` already does in full. Adding a second closure syntax is exactly "special syntax for a case already covered." | **No actual gap — skip** |
| `SAY`/`TEXT` localization convention | `SAY(`: 891, `TEXT(`: 598 | Clean pass on goal 1 — it's a stdlib function over a plain string, not a grammar feature. | **Add as a built-in function, not syntax, whenever localization is in scope** |
| Null-safe access `?.` and `?[...]` | 223 + 43 = 266 occurrences | The one real tension case: it is a new operator (goal 3), but it matches a mainstream convention (JS, C#, Swift, Kotlin, Dart — goal 2), and 266 real occurrences argue it isn't a corner case (goal 4 doesn't apply). Goal 3's "cost vs. keystrokes" concern is weaker here than for `++`/compound-assignment, because there's no eager/lazy or pre/post ambiguity to document — it's a single, unsurprising short-circuit-on-nil rule. | **Common and passes the goals on balance — worth real design attention, not an automatic yes** |
| Ternary `?:` | ~66+ (conservative, excludes `SAY`/`TEXT` lines) | Tension with goal 3 (new operator), but unlike compound assignment/`++` it **cannot** be replaced by a built-in function under goal 1 — a function's arguments are eagerly evaluated, so `pick(cond, a, b)` would evaluate both branches, changing behavior (and crashing on nil-guarded branches). If it's wanted at all, it has to be syntax. | **Genuinely needs a decision — no function-based escape hatch exists here** |
| `in` / `!in` membership testing (not originally asked about — flagged as a real gap found during the survey) | dozens of confirmed real uses | This is the textbook goal-1 case: `x in list` has no eager-eval problem a function would create, so `contains(list, x)` is a strict, goal-compliant substitute for a new operator. | **No new operator needed — cover with a built-in function** |
| `foreach` / range-`for` / C-style `for(;;)` | 29 + 18 + 24 = 71 occurrences | Not an operator, so goals 1/3 don't directly apply — this is a missing control-flow construct, not syntax proliferation. Zak currently has no way to iterate a list at all except hand-rolled `while` + index, which is a real ergonomic gap, not an obscure corner case (goal 4 doesn't apply either). | **Common — worth real design attention** |
| Compound assignment (`+=`/`-=`/`*=`/`/=`) | 65 occurrences | The textbook goal-3 case: unsurprising and ubiquitous (goal 2 is satisfied), but it is pure keystroke-saving sugar for `x = x + 1` with zero new capability — exactly what goal 3 says to weigh against proliferation. | **Moderate frequency, but fails goal 3 on its own terms — cheap win only if the team is comfortable with the added operators** |
| `++` | 39 occurrences | Fails goal 3 more than compound assignment does: pre/post-increment is a classic source of non-obvious behavior in other languages, and compound assignment (`+= 1`) already covers the same need without introducing that ambiguity. | **Redundant with compound assignment under these goals — skip** |
| `--` | 2 occurrences | Same reasoning as `++`, and the frequency is negligible besides. | **Skip** |
| Table-literal method members (`function name() {...}` inside a `{...}` literal) | 293 total `function` decls, 136 of them inside `{}` literals | Goal 4: this is already fully covered. | **No actual gap** — Zak's existing `field = function(self): ... end` record syntax already covers this; the only difference is Dinky's implicit `this` vs. Zak's explicit `self` parameter |
| Multi-var `local a, b` with no per-var initializer | 2 occurrences (`Helpers/Helpers.dinky:67`, `Helpers/DustHelpers.dinky:52`) | Goal 4: textbook obscure corner case, and the raw count confirms it. | **Rare — skippable** |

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

Reordered around the design goals rather than raw frequency alone — passing all four goals cleanly moves an item up regardless of its rank in the table above; failing goal 1 (a function would do) or goal 4 (already covered) moves it to "no action" even at high frequency.

1. **Comments** — zero design risk on every goal, the single biggest raw-frequency gap, worth doing regardless of anything else here.
2. **List/`Array` mutability** (Question 1) — genuinely reopened; the design goals (specifically goal 2, matching widely-used-language convention) now weigh toward giving the type reference identity, and a concrete `Array` API draft (renamed from `List`, backed by Elm's `Array` module) now exists for it — but this is still a semantics change to an already-implemented type and stays the user's call.
3. **`@expr` lazy thunks** — no new syntax needed at all: this is fully solvable today with a documented idiom (`function(): ... end` stored and called later), which also validates the existing door-linking design (`Notes.md:13-22`).
4. **`in`/`!in` membership and `SAY`/`TEXT`-style localization** — cheap, goal-1-compliant wins: cover both with built-in functions (`contains(list, x)`, a localization lookup function), no grammar change required.
5. **`foreach`/range-`for`/C-style `for`** — a real missing control-flow construct (not an operator, so goals 1/3 don't disqualify it), worth real design attention since Zak currently has no list-iteration story at all.
6. **Null-safe access (`?.`/`?[...]`) and ternary** — both common enough and pass the goals on balance (ternary in particular can't be done as a plain function, since a function would eagerly evaluate both branches), but each is a real new-operator decision, not a rubber stamp — worth dedicated design discussion rather than bundling with the cheap wins above.
7. **Threads/coroutines** — common and structurally significant in the source, but goal 1 reinforces Zak's existing scope call: if ever needed, solve it as a built-in/engine hook, not new syntax. Revisit only if timed/sequenced behavior turns out to be unworkable without it.
8. **Compound assignment** — passes goal 2 (ubiquitous, unsurprising) but fails goal 3 on its own terms (pure sugar, no new capability); a cheap win only if the team is comfortable accepting the added operators despite that.
9. **No action needed** — `@{}`/`@(){}` closures (goal 4: already covered by `function(...): ... end`), `++`/`--` (redundant with compound assignment, and `++`'s pre/post semantics are exactly the non-obvious-operator cost goal 3 warns about), table-literal methods (already covered), multi-var `local` (too rare).
