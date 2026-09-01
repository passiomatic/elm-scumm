# Dinky findings

Research notes comparing Zak's design against **Dinky**, the Squirrel-derived scripting language used by a real, shipped game — "Delores: A Thimbleweed Park mini-adventure" (Terrible Toybox / DeloresDev engine). The goal: sanity-check Zak's design decisions against how a real adventure game's scripts actually use their language, not just what the grammar allows in theory.

Sources:
- `design/Dinky Grammar.md` — reverse-engineered EBNF grammar for Dinky.
- `design/DeloresDev Engine Overview.md` — high-level Delores engine data model (rooms, actors, art pipeline, dialogue).
- The real shipped source at `/Users/andrea.peltrin/Projects/DeloresDev/Scripts/` (`Rooms/*.dinky`, `Helpers/*.dinky`, `Defines/*.dinky`) — actually read and grepped for this analysis, not inferred from the grammar doc alone.

Zak's state at the time of this analysis: see `design/Zak Language Implementation.md`. In summary — statement/expression split; `let`/assignment/if-else/while/return only (no `for`, no `foreach`, no `switch`); types String/Number(Float-only)/Bool/Nil/List/Record/Function; only Records are a reference/mutable-identity type (heap-backed); Lists are a plain immutable value (no index assignment, no in-place push/append); no comments syntax at all; no `?.`/null-safe access; no `++`/`--`; no compound assignment; no ternary; no coroutines/threads; no macro/preprocessor layer.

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

**Renamed `List` → `Array`.** Matches the name of the Elm module now backing it — no naming mismatch left on that side.

**Dinky dropped as a source from here on.** Its function names/return values turned out to be an inconsistent, undocumented reimplementation of something Squirrel already does cleanly (see the earlier Squirrel-array-analysis turn) — useful as *evidence that mutation matters*, useless as a naming or contract source. Everything below converges on exactly two sources instead: **Elm's real `Array` module** (pulled from `elm/core`'s `src/Array.elm`, not memory) as the primary, pure-functional source, and **Squirrel's real array class** (pulled from the official Squirrel repo's `doc/source/reference/language/builtin_functions.rst`) as the source for whatever mutation-in-place needs, since Squirrel is the language Dinky is actually derived from and documents its return-value conventions explicitly and consistently, which Dinky's own docs never did.

Elm's real `Array` module exports exactly this (`fromList`/`toList`/`toIndexedList` dropped below — they bridge Elm's *two* separate sequence types, irrelevant since Zak collapses to one `Array` type):

```
empty, isEmpty, length, initialize, repeat,
get, set, push, foldr, foldl, filter, map, indexedMap, append, slice
```

Squirrel's real `Array` class exports: `len`, `append`/`push` (synonyms), `extend`, `pop`, `top`, `insert`, `remove`, `resize`, `sort`, `reverse`, `slice`, `clear`, `map`, `apply`, `reduce`, `filter`, `find`. Plus one **global** constructor function, `array(size, [fill])` (confirmed in Squirrel's own `Global Symbols` section, not a Dinky invention).

**Superseded by a later pass — see below.** The three paragraphs immediately following this note (the `?`/`!`-everywhere resolution, its argument-order corollary, and the "full parity with Squirrel" `get`/`set`/`set!` resolution two paragraphs down) were revisited in a later design session, with two changes: (1) checking Ruby's *actual* documented convention (`docs.ruby-lang.org`) rather than gesturing at "Ruby/Scheme" from memory showed that Ruby reserves `!` for a method with a plain counterpart of the same name to contrast against (`sort`/`sort!`, `map`/`map!`) — its inherently-mutating methods with no such counterpart (`push`, `pop`, `delete`, `clear`, `concat`, `insert`) get no bang at all, which is the opposite of "every function that mutates gets `!` even when it never had a pure sibling." (2) Real evidence from `DeloresDev/Scripts/Helpers/InventoryHelpers.dinky` (the `_addInventory`/`removeInventory` no-write-back idiom) showed the pure half of a pair like `push`/`push!` is nearly useless for the exact use case that justifies having `push` at all — the caller only ever has an alias, never the owning field, so a pure result has nowhere to go. Current resolution (see `design/Zak Language Implementation.md`'s "Arrays" and "Identifiers and reserved words", and `design/Zak Built-in Functions.md`'s "Array"): collection functions are mutation-only where they mutate at all (`set`, `push`, no `!` suffix, no pure sibling), decided by a fixed targeted-edit-vs-whole-collection-derivation rule rather than a per-function naming choice; `remove`/`remove_value` was considered and deliberately deferred (not decided either way) after Squirrel/Dinky's `arrayfindremove` (first-match) and Ruby's `delete` (all-matches) turned out to disagree with each other.

**Resolved, superseding the previous resolution: `?`/`!` identifier suffixes, dual pure/mutating pairs restored.** Zak's grammar now allows an identifier to end in one optional `?` (predicate, returns `Bool`) or `!` (mutates its argument in place) — see `design/Zak Language Implementation.md`'s "Identifiers and reserved words". This directly resolves what the previous resolution (collapsing to mutating-only, plain names) had to accept as a cost: there's now a real, established (Ruby/Scheme), unambiguous textual marker for mutation, so there's no more reason to give up the pure Elm-mirrored half of `push`/`append`/`reverse`/`sort`/`sort_by` — both versions come back, same base name, `!` on the mutating one. It generalizes further than just those five: every `Bool`-returning function gets `?` too (`is_empty` → `empty?`, `member` → `member?`, `all`/`any` → `all?`/`any?`), and every function that mutates gets `!` even when it never had a pure sibling to disambiguate from (`insert_at!`, `remove_at!`, `pop!`, `resize!`, `clear!`, `apply!`) — mutation is now signaled the same way everywhere in the namespace, not just where a naming collision forced the issue.

This also fully resolves the old argument-order flag: since `!` alone now signals mutation, there's no more reason for mutating functions to use a different argument order than their pure counterpart — **every function in this namespace, pure or mutating, now puts its non-array arguments first and the array last**, matching Elm's real signatures throughout. A pure/mutating pair literally share the same signature, e.g. `Array.push(value, array)` / `Array.push!(value, array)` — differ only by `!`, exactly as proposed. `set_at`'s awkward name (invented specifically to avoid colliding with pure `set` before `!` existed) is retired too — it's just `Array.set!` now.

**Known, accepted gap, unchanged:** still no `Array.clone`/copy primitive (Squirrel has `clone()`; real Dinky code depends on it — `arrayshuffle(clone(x))` from the Q1 survey — specifically to opt back into a copy before mutating). Revisit if it turns out to matter in practice.

**Resolved: out-of-bounds semantics for `get`/`set`/`set!`.** Checked against the actual VM source rather than assumed: Squirrel's `arr[idx]`/`arr[idx] = val` both raise a hard runtime error for any `idx` outside `0 <= idx < length` (`squirrel/sqarray.h`'s `Get`/`Set`, `squirrel/sqvm.cpp`'s `Raise_IdxError`) — including negative indices (no Python-style "count from the end" at all) and no auto-growth on write, even at `idx == length`. Elm disagrees with itself instead: `get` returns `Nothing` for any out-of-range `idx` (negative or too-high), but `set` silently returns the array **unaltered** — not an error, not a crash. (Also corrected in passing: Dinky's `?[...]` null-safe operator is not native Squirrel at all — confirmed via Squirrel's own lexer, `squirrel/sqlexer.cpp`, where `?` is only ever a single-char ternary-operator token. It was a Dinky-only addition layered on top of Squirrel's hard-error default.)

**Zak's answer: full parity with Squirrel, not a split.** Both `Array.get` and `Array.set!` (and the pure `Array.set`) raise a runtime error on any out-of-range `index` — negative or `>= length`, no distinction between them, no auto-growth on write even at `index == length`. This supersedes the get-returns-`Nil` idea from the previous pass: on reflection, `get(index, array)` is a caller stating a specific, deliberate numeric position, much closer to Squirrel's own philosophy that an out-of-range index is almost always a caller mistake (an off-by-one, a stale length assumption) worth surfacing immediately — not the same kind of "legitimately might not be there" absence that `Maybe`→`Nil` was adopted for elsewhere in this draft. It also matches the reference manual's own division-by-zero precedent directly: an operation asked to do something ill-defined gets a hard error, not a silently-returned sentinel, for *both* the read and the write side now.

**Flagged, not silently swept under: this reopens a real consistency question with `head`/`tail`/`maximum`/`minimum`,** which still return `Nil` on an empty array elsewhere in this draft — also "asking for a position/value that isn't there." The distinction being drawn is that those four have no Squirrel counterpart at all (they're Elm-`List`-only additions; Squirrel has no opinion on them to match), whereas `get`/`set` are the one place a real Squirrel precedent exists and it says "error." Worth a conscious yes that this line is where the split falls (index-access errors, absence-of-a-value queries return `Nil`), rather than assuming it reads as obviously consistent to a scripter hitting both in the same session.

Not yet decided: the concrete shape of the error itself (Zak's `RuntimeError` type already has precedent for this kind of thing — `DivisionByZero`, `TypeError`, `WrongArgCount` — an `IndexOutOfBounds`-shaped addition would follow the same pattern, but the exact fields are an implementation question for whenever `get`/`set!` actually get built, not a design-doc one).

### Core v1 — ship this first

Everything else below this point is reference material, not a spec to build in one pass. Per design goals 3/4 (avoid proliferation, avoid solving corner cases before they're real), the right order is a small, evidence-backed core now, extended later only when a concrete script actually needs the next function — not the full Elm+Squirrel union up front. Six functions meet that bar today, each tied to a specific already-identified need:

| Zak | Why it's core | Return semantics |
|---|---|---|
| `Array.length(array)` | near-universal — everything else needs it to check bounds/emptiness | pure — `Number` |
| `Array.empty?(array)` | a one-line derivative of `length`, but "is the inventory empty" is common enough defensively that scripters shouldn't have to spell out `length(a) == 0` everywhere | pure — `Bool` |
| `Array.get(index, array)` | Zak currently has *zero* index-read capability at all — the most basic real gap found in this whole survey | pure — value, or a runtime error if `index` is negative or `>= length` (matches Squirrel exactly — see out-of-bounds semantics above) |
| `Array.set!(index, value, array)` | shipped alongside `get` rather than deferred, since read with no matching write is a half-finished capability; also the direct answer to the real swap idiom found in `Rooms/Note.dinky` | in-place — the array itself, or a runtime error if `index` is negative or `>= length` (no auto-growth — see out-of-bounds semantics above) |
| `Array.member?(value, array)` | the "does the player have X" check — ubiquitous in adventure-game verb logic | pure — `Bool` |
| `Array.push!(value, array)` | directly solves the Q1 `getInventory`/add-to-inventory idiom — the whole reason `Array` needs reference identity and mutation in the first place | in-place — the array itself |

**A Dinky-flavored `remove_value`/`remove_value!` was considered and dropped entirely, not deferred.** It would have no Elm or Squirrel counterpart at all — even Squirrel has no combined find-and-remove method (`remove(idx)` is index-only; removing by value is a two-step `find`-then-`remove` in real Squirrel code too), so it would really be Dinky's `arrayfindremove` convenience wearing this draft's naming, which is exactly the kind of thing the rest of this draft already stopped sourcing from. Removing a known value from an array is still fully expressible without it: `Array.filter` (Extended, already drafted, real Elm+Squirrel precedent) — `taylor.inventory = Array.filter(function(x): return x != key end, taylor.inventory)`.

**Worth being explicit about the one real consequence:** `filter` is pure — it hands back a new array rather than mutating in place, so it only removes the write-back-free idiom's "no-write-back" property, not the removal capability itself. For the direct case above (removing straight from a record field) that's already the reference manual's own established idiom and costs nothing. But it does *not* reproduce the specific `getInventory`-through-a-helper-function pattern from Q1 for the removal side — a `removeInventory`-style helper that only has the aliased array (not the owning record) would need `filter` plus an explicit write-back to the field, unlike `push!`, which still works through that alias with no write-back at all. If that specific pattern turns out to matter for removal too, the precedented route back to a no-write-back removal is `Array.remove_at!` (Extended, Squirrel's real `remove(idx)`) plus a value-to-index lookup — which means reviving `Array.find(value, array)` (Squirrel's real `find`, currently folded into `member?` and not its own function — see "not carried over" below) first. Neither is in Core v1 yet; add both if a script actually needs no-write-back removal.

Everything else already drafted below — `map`/`filter`/`foldl`/`foldr`/`slice`/`sort`/`sort!`/`reverse`/`reverse!`/`head`/`tail`/`take`/`drop`/`concat`/`all?`/`any?`/`sum`/`product`/`maximum`/`minimum`/`range`/`initialize`/`repeat`/`insert_at!`/`resize!`/`clear!`/`apply!`/`pop!`/`last`/`remove_at!`, plus the pure `Array.set`/`Array.push`/`Array.append`/`Array.append!` (Elm-mirrored siblings of core's `set!`/`push!`) — stays as backlog: real Elm/Squirrel precedent already worked out, ready to add the moment a script actually needs one, but nothing here is blocking anything today. (`find` is the one exception — not currently drafted anywhere, see above.)

### Extended — add from here only when something actually needs it

Five of Core v1's six (`length`, `empty?`, `get`, `member?`, `push!`) reappear in the tables below — that's intentional, not a duplication mistake: this section is the full Elm/Squirrel research those functions came from, kept as reference. `set!` doesn't have its own row below since it's shown paired with its pure sibling `set` in the pure/mutating pairs table.

**Construction and query:**

Elm's `empty`/`singleton` are dropped here, even though both are real Elm `Array`/`List` functions: Elm needs them because it has *no array literal syntax at all* (`[1,2,3]` in Elm is a `List`, not an `Array`), so `Array.empty`/`Array.fromList [x]` are the only way to build one. Zak already has array-literal syntax (`[]`, `[value]`) doing exactly the same job — mirroring these two would be a function for something the language's own syntax already covers, which fails design goal 4 (no special-case surface for something already expressible) even though it's a faithful Elm mirror. `repeat`/`initialize`/`range` (below) stay, since none of those can be written as a fixed literal — they depend on a runtime size or a computation.

| Zak | Elm version | Squirrel counterpart | Return semantics |
|---|---|---|---|
| `Array.repeat(n, value)` | `repeat : Int -> a -> Array a` | `array(size, [fill])` (global fn) | pure — new array |
| `Array.initialize(n, fn)` | `initialize : Int -> (Int -> a) -> Array a` | — | pure — new array |
| `Array.empty?(array)` | `isEmpty : Array a -> Bool` | — (idiom: `len() == 0`) | pure — `Bool` |
| `Array.length(array)` | `length : Array a -> Int` | `len()` | pure — `Number` |
| `Array.get(index, array)` | `get : Int -> Array a -> Maybe a` | — (native `arr[idx]` subscript, not a method — see the flag below) | pure — value, or a runtime error if `index` is negative or `>= length`; **note this deliberately does not follow Elm's `Maybe` here** — see out-of-bounds semantics above |
| `Array.member?(value, array)` | `member : a -> List a -> Bool` (List-only) | `find(value)` — returns index, not `Bool` | pure — `Bool`; Zak keeps Elm's `Bool` contract rather than Squirrel's index-or-`null` one |
| `Array.last(array)` | — (no Elm counterpart at all) | `top()` — peek, no mutation | pure — `Nil` on empty |

**Pure/mutating pairs — same name and signature, `!` marks the in-place version:**

| Zak (pure) | Zak (mutating) | Elm version | Squirrel counterpart | Mutating return semantics |
|---|---|---|---|---|
| `Array.set(index, value, array)` | `Array.set!(index, value, array)` | `set : Int -> a -> Array a -> Array a` | — (Squirrel uses native `arr[idx] = val` subscript-assignment, not a method — `set!` is a genuinely new call, not a mirrored one, since neither source language documents this as a function) | the array itself, or a runtime error if `index` is negative or `>= length` (no auto-growth — see out-of-bounds semantics above; note Elm's own pure `set` instead silently leaves the array unaltered on out-of-range, which `Array.set` here deliberately does *not* follow) |
| `Array.push(value, array)` | `Array.push!(value, array)` | `push : a -> Array a -> Array a` | `push(val)` / `append(val)` (synonyms) | the array itself |
| `Array.append(array_a, array_b)` | `Array.append!(array_a, array_b)` | `append : Array a -> Array a -> Array a` | `extend(array)` — note Squirrel's own `append` means the single-value case (Zak's `push`/`push!` above), not this one; Zak's `append`/`append!` behavior/mutation-target matches Squirrel's `extend` instead | `array_a` mutated in place |
| `Array.reverse(array)` | `Array.reverse!(array)` | `reverse` (List-only) | `reverse()` | the array itself |
| `Array.sort(array)` | `Array.sort!(array)` | `sort` (List-only) | `sort([compare_func])` | the array itself |
| `Array.sort_by(fn, array)` | `Array.sort_by!(fn, array)` | `sortBy : (a -> comparable) -> List a -> List a` | `sort(compare_func)` — **caveat**: Squirrel's `compare_func` is a comparator `(a,b) -> {-1,0,1}`, not a key-extractor like Elm's `sortBy`/Zak's `sort_by`; this row's Zak behavior follows Elm's contract, Squirrel's is only a naming precedent here, not a semantic one | the array itself |

Deferred, not because they fail the design goals but because a prerequisite type is missing: `partition`/`unzip` (need tuples, which Zak doesn't have), `sortWith : (a -> a -> Order) -> List a -> List a` (needs an `Order` type). Worth noting `sortWith`'s comparator contract is actually what Squirrel's `sort([compare_func])` matches, not `sortBy`'s key-extractor — so if Zak ever adds `Order`, `sort_with`/`sort_with!` would be the ones with a real Squirrel semantic match, and today's `sort_by`/`sort_by!` (key-extractor) only matches Squirrel on the name, not the contract.

**Pure transforms with no mutating sibling (both languages agree these don't mutate):**

| Zak | Elm version | Squirrel counterpart | Return semantics |
|---|---|---|---|
| `Array.slice(start, end, array)` | `slice : Int -> Int -> Array a -> Array a` | `slice(start, [end])` | pure — new array; both languages agree almost exactly (Elm requires `end`, Squirrel defaults it to the array's length) |
| `Array.map(fn, array)` | `map : (a -> b) -> Array a -> Array b` | `map(func(value, [index], [arr]))` (mutating counterpart is `apply!`, below) | pure — new array; Squirrel's callback can also see the index/array, Elm's can't |
| `Array.indexed_map(fn, array)` | `indexedMap : (Int -> a -> b) -> Array a -> Array b` | — (covered by `map`'s optional index argument) | pure — new array |
| `Array.filter(predicate, array)` | `filter : (a -> Bool) -> Array a -> Array a` | `filter(func(index, val))` | pure — new array; note Squirrel's callback takes `(index, value)`, Zak follows Elm's `(predicate, array)` order instead |
| `Array.foldl(fn, initial, array)` / `Array.foldr(...)` | `foldl`/`foldr : (a -> b -> b) -> b -> Array a -> b` | `reduce(func(prevval, curval), [initializer])` | pure — scalar; **gotcha**: Squirrel's callback takes `(accumulator, element)`, Elm's (and Zak's) takes `(element, accumulator)` — reversed order between the two source languages, not just a naming difference |

**Elm-only additions — no Squirrel counterpart at all, kept because Elm's `List` module already defines them and Zak has only one sequence type to hang them on:**

| Zak | Elm version | Squirrel counterpart | Return semantics |
|---|---|---|---|
| `Array.head(array)` / `Array.tail(array)` | `head`/`tail` | — (idiom: `arr[0]`/`slice(1)`) | pure — `Maybe` → `Nil` on empty |
| `Array.take(n, array)` / `Array.drop(n, array)` | `take`/`drop` | — (idiom: `slice(0,n)`/`slice(n)`) | pure — new array |
| `Array.range(lo, hi)` | `range` | — | pure — new array |
| `Array.filter_map(fn, array)` | `filterMap` | — | pure — new array |
| `Array.concat(array_of_arrays)` | `concat` | — | pure — new array |
| `Array.all?(predicate, array)` / `Array.any?(predicate, array)` | `all`/`any` | — | pure — `Bool` |
| `Array.maximum(array)` / `Array.minimum(array)` | `maximum`/`minimum` | — | pure — `Maybe` → `Nil` on empty |
| `Array.sum(array)` / `Array.product(array)` | `sum`/`product` | — | pure — `Number` |

**Mutating only, no pure sibling at all — Squirrel-sourced, `!` still applied for consistency even though there's no plain-named twin to disambiguate from.** This half only makes sense if `Array` gets reference identity, and it's what makes that decision meaningful in practice (see above). Return-value convention is Squirrel's own, applied consistently: bulk mutators return the array itself, removal returns the removed element:

| Zak | Elm version | Squirrel counterpart | Return semantics |
|---|---|---|---|
| `Array.insert_at!(index, value, array)` | — (Elm's `Array` has no insert-at-index at all, only overwrite-existing-index via `set`) | `insert(idx, val)` | in-place — the array itself |
| `Array.remove_at!(index, array)` | — | `remove(idx)` | in-place — **the removed element** |
| `Array.pop!(array)` | — (no Elm counterpart at all) | `pop()` | in-place — **the removed (last) element** |
| `Array.resize!(size, fill, array)` | — | `resize(size, [fill])` | in-place — the array itself |
| `Array.clear!(array)` | — | `clear()` | in-place — Squirrel's own doc doesn't state a return value here; treated as the array itself for consistency with the rest of this table, not a mirrored guarantee |
| `Array.apply!(fn, array)` | — (Elm has no in-place map at all) | `apply(func(value, [index], [arr]))` | in-place — replaces every element with `fn`'s result; Squirrel's own doc doesn't state a return value here either, same caveat as `clear!` |

Not carried over from Squirrel at all: `tostring()`/`weakref()` (generic object methods, not array-specific, and Zak has neither concept); `find`'s index-or-`null` contract is folded into `member?`'s `Bool` contract above rather than kept as its own row, per design goal 3 (avoid two functions for one underlying search operation).

**Still not decided, flagged rather than baked in silently:**

1. **`Array.get`/`Array.set` as functions vs. `array[index]` subscript syntax — a genuine goal-1-vs-goal-2 conflict, not a one-sided call.** Neither Dinky nor Squirrel has a `get`/`set` function for indexed access at all; both use `[]` as a plain postfix operator on any expression (`some_array[66]` reads, `some_array[66] = value` writes — confirmed straight from Squirrel's own reference manual and from Dinky's grammar, `design/Dinky Grammar.md:238-244`, where `"[" expression "]"` is just one more `trailer` alongside `.field` and `(...)` calls). `Array.get`/`Array.set` were proposed here specifically to satisfy design goal 1 (prefer a built-in function over new syntax) — but `array[index]` read/write is close to universal across mainstream languages (C, JS, Python, Lua, Squirrel, Ruby...), which is exactly the kind of widely-used-language convention design goal 2 (avoid surprising behavior) says to follow. So this isn't goal 1 automatically beating goal 2 the way it did for `in`/ternary earlier — indexed access is arguably the one place goal 2 outweighs goal 1, since `arr.get(0)`/`Array.get(0, arr)` reads as unusual friction to anyone coming from *any* of those languages, Dinky/Squirrel included. Not resolved here; needs a deliberate choice between keeping `Array.get`/`Array.set` as the goal-1-compliant answer, or adding `[]` subscript syntax (read via `array[index]`, and, if `Array` gets reference identity, write via `array[index] = value` too) as a justified exception to "avoid new operators."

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
