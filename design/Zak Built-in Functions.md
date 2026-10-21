# Zak built-in functions

All the functions follow the snake_case convention and when it makes sense they are grouped into a table, like `Math`, `Array` and so on.

Everything on this page is always available in a real Zak program, regardless of what (if anything) the embedding game wires up itself — the same way `true`/`false`/`nil` always are. This is part of the language, not something a game opts into the way a game-specific function (a hypothetical `walk_to`, say) would be. (Implementation-wise: `Zak.Interpreter.run`/`initialWorld`/`runIncremental` guarantee this automatically. `Array`/`Table` are the one exception guaranteed everywhere, including `Zak.Interpreter.runExpr` — a real technical necessity, not a preference, since `.field`/`[index]` syntax shares their implementation. `runExpr`, meant for evaluating a single already-scoped expression rather than a full program, deliberately does *not* auto-include `Math`/`String`/`Debug`/`type` — a caller that wants them there can still pass them in explicitly.)

## Math

| Function | Description |
|---|---|
| `Math.pi` | Pi. A constant, not a function — write `Math.pi`, not `Math.pi()`. |
| `Math.cos(x)` | Cosine of angle `x`, in radians. |
| `Math.sin(x)` | Sine of angle `x`, in radians. |
| `Math.tan(x)` | Tangent of angle `x`, in radians. |
| `Math.acos(x)` | Inverse cosine, in radians. `x` outside `[-1, 1]` is a `DomainError`, not a silent `NaN` — same treatment as `Math.sqrt`, below. |
| `Math.asin(x)` | Inverse sine, in radians. `x` outside `[-1, 1]` is a `DomainError`, not a silent `NaN` — same treatment as `Math.sqrt`, below. |
| `Math.atan(x)` | Inverse tangent of the ratio `x`, in radians. Only returns angles in a half-circle range; use `Math.atan2` for the angle to a point. |
| `Math.atan2(y, x)` | Angle, in radians, to the point `(x, y)` — full-circle range. Note the argument order: `y` comes first. |
| `Math.round(x)` | Rounds `x` to the nearest whole number. Ties round up (toward positive infinity): `Math.round(1.5) == 2`, `Math.round(-1.5) == -1`. |
| `Math.sqrt(x)` | Square root of `x`. Negative `x` is a `DomainError`, not a silent `NaN` — matches `checkedDivide`'s own "guard the domain, don't let a `NaN`/`Infinity` leak into later arithmetic" precedent for `/`/`//`. |
| `Math.abs(x)` | Absolute value of `x`. |
| `Math.min(a, b)` | The smaller of `a` and `b`. Number-only — `TypeError` on anything else, same as every other `Math` function (deliberately *not* implemented via Zak's own `<`, which also accepts strings). |
| `Math.max(a, b)` | The larger of `a` and `b`. Number-only, same rationale as `Math.min`. |

```
Math.cos(Math.pi / 3)   -- 0.5
Math.atan2(1, 1)        -- 0.785... (45 degrees)
Math.round(1.5)         -- 2
Math.round(-1.5)        -- -1
Math.sqrt(16)           -- 4
Math.abs(-4)            -- 4
Math.min(3, 7)          -- 3
Math.max(3, 7)          -- 7
```

## Array

**`array` comes first, in every function below.** This wasn't always true — `array` used to come *last*, by analogy with Elm's own `Array.append other array`-style signatures. That analogy didn't actually hold: Elm's own last-argument convention only pays off because Elm curries and has `|>`, neither of which Zak has, while both of Zak's real reference languages put the target first (Lua's `table.insert(t, pos, value)`/`string.gsub(s, pat, repl)`; Squirrel's dot-method-call, `a.append(x)`, receiver first via the position before the dot — both verified directly, not assumed). Moved to match that real precedent instead (see "Arrays"/"Tables" in the language reference for the fuller history).

Every function below follows one rule for whether it mutates (see "Arrays" in the language reference for the full explanation): a **targeted edit** — you already know exactly what's changing, a slot, an appended value, or the last element — mutates `array` directly, so every other reference to the same array sees the change; a **whole-collection derivation** — computed via a caller-supplied function over every element — never mutates, and always returns a new value instead. None of these get a `!` suffix: there's no plain/mutating pair to disambiguate for any of them, only ever one behavior per function. `Array.pop` is a targeted edit that *returns the removed value instead of the array* — the one place this table's return value doesn't follow the "mutators return the array itself" pattern `set`/`push` use, matching real precedent (JS, Python, Ruby, Lua, and Squirrel's own `pop` all return the popped element, not the container). `Array.clone` is a third, smaller case, neither of the above: pure like a derivation, but with no caller-supplied function at all — just a plain structural copy. `Array.each` is a fourth case: a caller-supplied function over every element, like a derivation, but for the side effect alone — it never mutates `array` itself and returns `nil` rather than a new array, matching Gleam's own `list.each` ("calls a function for each element ..., discarding the return value") and Ruby's `each`.

`get`/`set` are bounds-checked: `index` must be `0 <= index < length(array)` — a negative or too-high `index` is an error, not `nil`. `index` must also be a whole number — `2.0` is fine (indistinguishable from `2`, since Zak has only one `Number` type), but a genuinely fractional value like `2.5` is an error rather than being silently rounded or truncated to a neighboring slot, the same way an out-of-bounds index is an error rather than clamping.

| Function | Description | Mutation / return |
|---|---|---|
| `Array.length(array)` | Number of elements in `array`. | read-only |
| `Array.is_empty(array)` | True if `array` has no elements. | read-only |
| `Array.get(array, index)` | Element at `index` (0-based). | read-only |
| `Array.get_default(array, index, default)` | Like `Array.get`, but `default` instead of erroring if `index` is out of range. A non-integer `index`, or a non-`Array` `array`, is still a hard error — only an out-of-range index is softened. | read-only |
| `Array.set(array, index, value)` | Sets `index` to `value`. | mutates `array`; returns `array` |
| `Array.push(array, value)` | Appends `value` to the end of `array`. | mutates `array`, growing it by one; returns `array` |
| `Array.append(array, other)` | Appends every element of `other` to the end of `array`, in order — `push` generalized to a whole array's worth of elements at once, not a pure combine (see the language reference's "Arrays" section for why). `other` is left untouched. | mutates `array`, growing it by `other`'s length; returns `array` |
| `Array.pop(array)` | Removes and returns the last element of `array`. An empty `array` is currently an error, not `nil` — an open point, not a settled decision (see the language reference's "Arrays" section). | mutates `array`, shrinking it by one; returns **the removed value**, not `array` |
| `Array.contains(array, value)` | True if `value` is present anywhere in `array`. Note this checks *element contents*, not an index — the `Table` counterpart, `Table.contains(table, name)`, checks a field *name* instead, the same way Python's `in` checks values on a list but keys on a dict. | read-only |
| `Array.clone(array)` | A new array with the same elements as `array` — a shallow copy: top-level elements are independent afterward, but a nested array/table inside is still the same one, shared by reference. | pure; returns a new array |
| `Array.each(array, fn)` | Calls `fn(element)` once per element, in order, for the side effect alone — discards whatever `fn` returns. An empty `array` is a no-op. | read-only; returns `nil` |
| `Array.map(array, fn)` | A new array with `fn(element)` in place of every element. | pure; returns a new array, same length |
| `Array.indexed_map(array, fn)` | Like `map`, but `fn` also receives each element's index: `fn(index, element)`. | pure; returns a new array, same length |
| `Array.filter(array, predicate)` | A new array holding only the elements where `predicate(element)` is `true`. | pure; returns a new array |
| `Array.foldl(array, fn, initial)` | Reduces `array` to a single value, left to right: `fn(element, accumulator)`, starting from `initial`. | pure; returns a value, not necessarily an array |
| `Array.foldr(array, fn, initial)` | Like `foldl`, but right to left. | pure; returns a value, not necessarily an array |
| `Array.range(lo, hi)` | A new array of consecutive integers from `lo` to `hi`, inclusive of both. | pure; returns a new array |

`Array.range` doesn't fit the mutate/derive split above — there's no existing array to edit or derive from, it's a constructor (and no `array` argument to put first, either). It's empty, not an error, when `lo > hi` (`Array.range(6, 3) == []`), matching Elm's own `List.range` exactly.

```
let a = [1, 2, 3]
Array.length(a)              -- 3
Array.is_empty(a)             -- false
Array.get(a, 1)               -- 2
Array.get_default(a, 1, 0)   -- 2
Array.get_default(a, 9, 0)   -- 0 (index 9 is out of range, so the default)
Array.contains(a, 2)         -- true
Array.clone(a)                -- [1, 2, 3], a different array from a
Array.each(a, function(x): print(x) end)   -- prints 1, then 2, then 3; a unchanged

Array.set(a, 0, 99)           -- a is now [99, 2, 3]
Array.push(a, 4)              -- a is now [99, 2, 3, 4]
Array.append(a, [5, 6])       -- a is now [99, 2, 3, 4, 5, 6]
Array.pop(a)                  -- 6; a is now [99, 2, 3, 4, 5]

Array.map(a, function(x): return x * 2 end)              -- [198, 4, 6, 8]; a unchanged
Array.filter(a, function(x): return x > 2 end)            -- [99, 3, 4]; a unchanged
Array.foldl(a, function(x, acc): return acc + x end, 0)   -- 108

Array.range(3, 6)            -- [3, 4, 5, 6]
Array.range(3, 3)            -- [3]
Array.range(6, 3)            -- []
```

## Table

Dot syntax (`table.field`, `table.field = value`) already covers reading and writing a field — see "Tables" in the language reference. `Table.get`/`Table.set` exist only for the one thing dot syntax structurally can't do: a field name that's a runtime value rather than a literal identifier, e.g. `Table.get(actor, field_name_variable)`. Behavior-wise they're not a different pair of rules, just a callable spelling of the same two operations: `Table.get` errors if the field doesn't exist, same as reading `table.field` does; `Table.set` always mutates in place, creating the field if it's missing, same as assigning `table.field = value` does — the same targeted-edit-mutates rule `Array.set`/`Array.push` follow. `table` comes first here too, same reasoning and history as `Array`'s own move, above.

`contains`/`get_default` exist for the opposite reason — not a computed field name, but a way to avoid the hard error a missing field otherwise raises (see "No null-safe/optional field access" in `design/Zak Language Implementation.md`). Zak has no exception handling, so `Table.get`/dot access erroring on a missing field is otherwise impossible to probe for or recover from at all. Kept in lockstep with `Array`'s own `contains`/`get_default` rather than only fixing this on one side — see `Array`'s own note above for why `contains` means something slightly different per container (values for `Array`, field names for `Table`) without it being an inconsistency.

`each` is the other function kept in lockstep with `Array` — same signature shape (`table` first, callback last), same "side effect only, returns `nil`" contract. The one difference: it hands `fn` two arguments, `(name, value)`, not one, since a table field has both. Field order is `Dict`'s own natural (key-sorted) order, not insertion order — a known, currently-unresolved gap, see the open point in `design/Zak Language Implementation.md`.

| Function | Description | Mutation / return |
|---|---|---|
| `Table.get(table, name)` | Value of the field named `name` (a `String`) on `table`. | read-only |
| `Table.get_default(table, name, default)` | Like `Table.get`, but `default` instead of erroring if `name` isn't present. A non-`Table` `table` is still a hard error — only a missing field is softened. | read-only |
| `Table.set(table, name, value)` | Sets the field named `name` to `value`, creating it if it doesn't already exist. | mutates `table`; returns `table` |
| `Table.contains(table, name)` | True if `table` has a field named `name`. The only way to test for a field's presence without risking the error `get`/dot access would raise for a missing one. | read-only |
| `Table.clone(table)` | A new table with the same fields as `table` — a shallow copy, same semantics as `Array.clone`: top-level fields are independent afterward, but a nested array/table inside is still the same one, shared by reference. | pure; returns a new table |
| `Table.each(table, fn)` | Calls `fn(name, value)` once per field, in `Dict`'s natural (key-sorted, not insertion) order, for the side effect alone — discards whatever `fn` returns. An empty `table` is a no-op. | read-only; returns `nil` |

```
let r = { x = 1 }
Table.get(r, "x")              -- 1
Table.set(r, "x", 99)          -- r is now { x = 99 }
Table.set(r, "y", 2)           -- r is now { x = 99, y = 2 }
Table.contains(r, "y")          -- true
Table.contains(r, "z")          -- false
Table.get_default(r, "z", 0)   -- 0 (no "z" field, so the default)
Table.clone(r)                 -- { x = 99, y = 2 }, a different table from r

-- copy every field of one table onto another, e.g. an actor-defaults factory:
let instance = Table.clone(base_actor)
Table.each(actor, function(name, value): Table.set(instance, name, value) end)
```

## Global functions

Unlike everything else on this page, `type` isn't grouped into a namespace — it's a bare global, `type(value)`, not `Something.type(value)`. It doesn't belong to any particular category the way `Math`/`Array`/`Table`/`String`/`Debug` do, and every language Zak already draws from that has an equivalent exposes it as a bare global too (Squirrel and Lua, verified against their real source). Logging (`print`/`debug`/`info`/`warning`/`error`, as they used to be called) used to live here for the same reason, but moved out into its own `Debug` namespace once there were enough of them to be a real category — see "Debug" below.

| Function | Description | Mutation / return |
|---|---|---|
| `type(value)` | The name of `value`'s runtime type, as a lowercase `String`: `"string"`, `"number"`, `"bool"`, `"nil"`, `"array"`, `"table"`, `"function"`. | read-only |

```
let value = "I'm a string"
if type(value) == "string":
    ...
end
```

`type` is the only way a script can inspect a value's runtime type at all — Zak has no exception handling, so there's no way to probe for it indirectly either. It's lowercase even though this page's `TypeError` messages elsewhere capitalize these same names ("expected Array, got Number") — a deliberate difference in register, not an inconsistency: those read like sentence fragments, `type(value)` returns a token meant for direct `==` comparison against a string literal, matching Lua's `type`/Squirrel's `type` convention exactly, `"table"` included — this type used to be called `"record"` specifically to read as a Zak-only concept rather than borrowed table terminology, but that backfired the other way: `record` reads as an invitation to expect Elm-record semantics (fixed fields, no `Table.set` mutation) this type deliberately doesn't have, so `type` now says `table`, same as Lua/Squirrel's own closest equivalent.

## Debug

Logging, plus `assert` — things a script does purely to help whoever's writing/debugging it, never anything the game logic itself depends on. Used to be five bare globals (`print`/`debug`/`info`/`warning`/`error`); grouped into this namespace and renamed once there were enough of them, and enough of a shared theme, to be a real category rather than "no better home."

| Function | Description | Mutation / return |
|---|---|---|
| `Debug.log(value)` | Logs `value` (a `String` — no other type is accepted) at the ordinary severity, equivalent to the browser's own `console.log`. | read-only; returns `nil` |
| `Debug.log_debug(value)` | Same as `log`, at debug severity (`console.debug`) — most browsers hide this behind DevTools' "Verbose" filter by default, so it's the one of the five that can look like it did nothing until that's known. | read-only; returns `nil` |
| `Debug.log_info(value)` | Same as `log`, at informational severity (`console.info`). | read-only; returns `nil` |
| `Debug.log_warning(value)` | Same as `log`, at warning severity (`console.warn`). | read-only; returns `nil` |
| `Debug.log_error(value)` | Same as `log`, at error severity (`console.error`). | read-only; returns `nil` |
| `Debug.assert(expr, message)` | Checks `expr` is `true`. If it's `false`, halts the script with a runtime error carrying `message` — or the default message `"assertion failed"` if `message` is omitted. `expr` must be a real `Bool` (no truthy coercion); `message`, when given, must be a `String`. Modeled directly on Squirrel's own `assert`, verified by actually running it. | read-only; returns `nil` on success |

```
Debug.log("Hi there!")
Debug.log_debug("only visible with the console's Verbose filter enabled")
Debug.log_info("an informational message")
Debug.log_warning("something worth a second look")
Debug.log_error("something actually wrong")

Debug.assert(1 + 1 == 2, "arithmetic is broken")   -- silent, expr is true
Debug.assert(false, "this halts the script")        -- runtime error: "this halts the script"
Debug.assert(false)                                 -- runtime error: "assertion failed"
```

The five severities were chosen to match the handful of `console.*` methods a browser actually renders *differently* (`log`/`debug`/`info`/`warn`/`error`), not the much wider "everything `console` offers" (MDN's own reference lists `table`/`group`/`assert`/`trace`/`count`/`time`/... well beyond this) — real filtering and color-coding by severity then come from the browser's own DevTools for free, no UI of Zak's own needed for that.

**No `Debug.log` (Elm's own) involved anywhere here, despite the name.** Every native function's signature is a pure transformation of interpreter state, with no channel at all to communicate anything to the outside world — so a logging native's *entire* job is appending a `{ level, message }` entry to `State.pendingLogs` (`Zak.Runtime`), still fully pure. Turning a queued entry into a real console call is `Zak.Interpreter.drainLogs` and, past that, the embedder's own job, via a port — `Tools/ZakRunner.elm` is the first (and so far only) embedder wired up to do this; `Main.elm` doesn't run Zak scripts yet, so there's nothing there to wire it into today, but the same `drainLogs` + port pattern transfers directly once it does. `walk_to`/`say_line`-style game-specific natives (sketched in the original overview) will eventually want this same kind of channel — `pendingLogs` is deliberately just plain queued data (not a callback/continuation the way `Thread`'s `state.threads` is), which is the part of this design that generalizes.

**`Debug.assert` is the language's first variable-arity native.** Every other function on this page enforces exactly one argument count; `assert` accepts one or two, matching Squirrel's own optional-message `assert` exactly (confirmed directly: `assert(false)` alone still produces a real, specific default message, not silence or a generic arity error). Too few or too many arguments still reports `WrongArgCount`, whichever bound (1 or 2) was actually violated — the same "expected reports whichever bound was violated" rule `function(a, b=1): ... end`-style default parameters already use for a Zak-*defined* function's own arity (see "Functions in depth" in `design/Zak Language Implementation.md`), just needed by a native for the first time here.

## String

A namespace for string-related functions. `from` was the seed of it; `length`, `is_empty`, `reverse`, `replace`, and `append` are its first real *manipulation* functions — Zak's counterparts to Elm's `String.length`/`String.isEmpty`/`String.reverse`/`String.replace`/`String.append` — added the same "small, evidence-backed core, extended later" way `Array`'s own build-out already followed. `slice` landed the same way, once porting real DeloresDev's `VERB_OK` mechanism needed to derive a name like `"verb_ok_dance"` from `"verb_dance"` — inserting text after a known prefix, not something any whole-string function above can do. `split` came with the story system: a subject's `for_story` can name several stories, comma-separated.

Every function below is pure, with no mutating form and no `!` suffix for any of them — not a per-function naming choice, but because a `String` has no identity to mutate in the first place: unlike `Array`/`Table`, a `String` value carries its own contents directly rather than referencing a shared, mutable heap cell (see "Strings" in the language reference). The mutate-vs-derive question "Arrays" describes simply doesn't arise here.

| Function | Description | Mutation / return |
|---|---|---|
| `String.from(value)` | `value`'s display string. Accepts any type — there's a representation for every one, so the only possible error is calling it with the wrong number of arguments. | read-only |
| `String.length(string)` | Number of characters in `string`. Counts UTF-16 code units, not user-perceived characters: an astral-plane character (most emoji) is stored as a surrogate pair and counts as 2 — inherited directly from Elm's own `String.length`, not adjusted for here. | read-only |
| `String.is_empty(string)` | True if `string` has no characters. Naming matches `Array.is_empty` exactly. | read-only |
| `String.reverse(string)` | `string`, reversed. Inherited directly from Elm's own `String.reverse`: surrogate-pair aware (an emoji reverses as one whole unit, not two swapped halves), but not grapheme-cluster aware (a base character plus a separate combining-diacritic code point can still come back scrambled). | pure; returns a new string |
| `String.replace(string, needle, replacement)` | `string`, with every occurrence of `needle` swapped for `replacement`. Subject first, matching `String.append`/`String.format` and real precedent (Lua's `string.gsub(s, pattern, repl)`) — not target-last the way this used to read, back when `Array`/`Table` put their own target last too (see "Arrays" in the language reference for that history). | pure; returns a new string |
| `String.slice(string, start, end)` | `string`, from `start` up to but not including `end` (half-open, 0-based). `end` is optional, defaulting to `string`'s own length — matching Lua's own `string.sub(s, i, j=-1)`. See below for the two deliberate divergences from Lua/Squirrel's own `sub`/`.slice()`. | pure; returns a new string |
| `String.split(string, separator)` | A new array of the pieces of `string` between each occurrence of `separator`, in order — Elm's own `String.split`. DeloresDev's `strsplit(string, marker)` takes a single-character marker; this takes any separator, a single character being the common case (`for_story`'s comma lists, `"thimbleweed_county,videogames"`). Adjacent or edge separators give empty pieces; an empty separator splits into single characters. | pure; returns a new array |
| `String.append(a, b)` | `a`, with `b` appended. A callable spelling of `a ++ b` — its main reason to exist is that Zak operators aren't reified as callable values, so this is the one way to pass string-concatenation as a function argument, e.g. `Array.foldr(list_of_strings, String.append, "")` (note: `foldr`, not `foldl` — `foldl`'s `fn(element, accumulator)` order builds the result backwards). | pure; returns a new string |
| `String.format(format, args)` | Substitutes each `%s`/`%d`/`%f`/`%%` in `format`, in order, with values from `args` (an `Array`). See "String.format" below for the full rules. | pure; returns a new string |

An empty `needle` in `String.replace` is deliberately **not** a special case: `String.replace("abc", "", "-")` returns `"a-b-c"`, inserting `replacement` between every character, exactly matching Elm's own `String.replace` (built from `join after (split before string)`, and from JS's own `"abc".split("")` underneath that). Surprising on first read, but this is a real, deterministic value, not a corrupted or undefined one — unlike a zero divisor or an empty-array `pop`, which *are* hard errors — so it stays in the same "inherited from Elm, documented rather than guarded against" bucket as `Math.round`'s tie-breaking or `Array.range`'s `lo > hi` case, rather than the "hard error on a degenerate input" bucket those two are in.

`String.slice` diverges from its two closest real precedents (Lua's `string.sub`, Squirrel's `.slice()`) in two deliberate ways, both settled by design discussion rather than copied wholesale:

- **No negative-index "count from the end" behavior.** Both reference languages (and Elm's own `String.slice`, which this wraps) treat a negative `start`/`end` as counting backward from the string's own end. Zak doesn't — `start`/`end` are plain non-negative positions, matching `Array.get`'s own index philosophy (`0 <= index`, no wraparound) rather than importing a second meaning for the same argument slot that no real use case here actually needs.
- **A negative or non-whole-number `start`/`end` is a hard error** — `NegativeIndex`/`NotAnInteger` respectively — again matching `Array.get`'s "this input is wrong, don't silently do something else" stance, not Lua's fully permissive clamping of *every* out-of-range case.

Everything else about a bad range is ordinary, unremarkable clamping, the same convention Lua/Python/JS all already use for a plain out-of-range slice — not a `Math.sqrt`-style silently-wrong value worth guarding against: an `end` past `string`'s own length just clamps to the length, and `start >= end` (after clamping) yields `""`.

```
String.length("hello")               -- 5
String.is_empty("")                  -- true
String.reverse("hello")              -- "olleh"
String.replace("banana", "a", "o")   -- "bonono"
String.replace("abc", "", "-")       -- "a-b-c" (a replacement between every character, not one at each end)
String.slice("verb_dance", 5, 10)    -- "dance"
String.slice("verb_dance", 5)        -- "dance" (end omitted -- through the end of the string)
String.slice("abc", 0, 999)          -- "abc" (end past the string's length clamps, no error)
String.slice("abc", 2, 1)            -- "" (start >= end, no error)
String.split("a,b", ",")             -- ["a", "b"]
String.split(",a,", ",")             -- ["", "a", ""] (edge separators give empty pieces)
String.append("foo", "bar")          -- "foobar", same as "foo" ++ "bar"
```

`++` (string concatenation) is deliberately strict: both sides must already be a `String`, no coercion, matching every other operator/native in the language (`Math` functions, `Array.get`'s bounds check, `print` itself). `String.from` is the explicit conversion step that makes building a message out of literal text and a computed value possible without weakening that strictness:

```
let shots = 99
"I have " ++ String.from(shots) ++ " shots left"    -- "I have 99 shots left"
```

Per-type behavior:

| Value | Result |
|---|---|
| `String` | itself, unquoted |
| `Number` | e.g. `String.from(99) == "99"` (not `"99.0"` — verified against Elm's own `String.fromFloat`, which `String.from` uses directly) |
| `Bool` | `"true"` / `"false"` |
| `Nil` | `"nil"` |
| `Array` / `Table` / a function | a fixed placeholder (`"<array>"`, `"<table>"`, `"<function>"`) — deliberately **not** a recursive, field-by-field rendering |

That last row is a deliberate scope limit, not an oversight: a Zak array or table can hold a reference to itself (`Array.push(a, a)`), so a naive recursive printer risks looping forever on a cycle. Solving that safely is a real, separate problem, left for whenever a script actually needs deep printing rather than being solved prematurely as a side effect of this.

Unlike `print`, `String.from` needs no `Debug.*` stand-in and no side-effect channel at all — converting a `Value` to a `String` is pure, so it's a plain, permanent, hand-written formatter, safe under `elm make --optimize` from the start.

### String.format

Checked directly against Lua's own manual, Squirrel's real `sqstdstring.cpp` source, and Python's own docs before deciding what to leave out, not just what to include — all three ship a real `printf`-derived format mini-language (C's flag/width/precision layer, plus assorted extras: Lua's `%q`/`%p`/hex floats, Python's `%r`/`%a`/dynamic `*` width/`%(name)s` mapping keys, the shared octal/hex/exponential/general-float family `%o`/`%x`/`%X`/`%e`/`%g`). `String.format` is a deliberately small slice of that: five directives, nothing else.

| Directive | Behavior |
|---|---|
| `%s` | Accepts **any** value and converts it to its display form — literally the same formatter `String.from` uses. Matches Lua's and Python's own tolerant `%s` (both auto-convert), not Squirrel's stricter "string expected" error. |
| `%d` | Accepts a `Number`. A fractional value is truncated toward zero, not rounded (`String.format("%d", 5.7) == "5"`, `String.format("%d", -5.7) == "-5"`) — confirmed this is what Lua, Squirrel, *and* Python's own `%d` all actually do (checked directly, including the negative case), not assumed from C habit. This is a deliberate exception to Zak's usual stance on a non-whole-number where a whole one's expected (`Array`'s index handling is a hard `NotAnInteger` error) — matching all three references here instead, and one of the actual motivating reasons for `String.format` existing at all: turning a computed float straight into a whole-number display value with no separate rounding step first. |
| `%f` | Accepts a `Number` and shows its full, natural value — the fractional part is *kept*, unlike `%d`. No fixed decimal-place count yet: backed by the same `String.fromFloat`-based formatting `String.from`'s own `Number` case already uses, so `String.format("%f", 5)` is `"5"`, not `"5.000000"` the way C's `%f` (and Lua's/Squirrel's/Python's, which all default to 6 decimal places) would show it — that guaranteed decimal-place count is exactly what precision support adds once it lands (see "Explicitly deferred" below). Unlike `%s`, a non-`Number` argument is a hard `TypeError` — the reason `%f` already earns its keep separately from `%s` today, before precision makes the distinction sharper still. |
| `%x` / `%X` | Accepts a `Number` — lowercase/uppercase hex, same truncate-toward-zero rule as `%d`, and the same `TypeError` on a non-`Number`. Checked directly against real Squirrel/Lua: their own `%x` on a negative value prints the fixed-width two's-complement bit pattern (`format("%x", -1)` is 16 `f`s, a 64-bit C `int`) — not portable to Zak, whose `Number` has no fixed integer width anywhere else in the language, so there's no principled width to wrap around. Zak's `%x`/`%X` sign-prefix instead (`String.format("%x", [-255]) == "-ff"`), matching `Hex.toString` (`rtfeldman/elm-hex`, the same package `Engine.Helpers`'s own color-parsing already depends on) exactly rather than inventing a new rule. |
| `%%` | A literal `%` in the output. Consumes no argument — same as all three references. |

`args`' length must equal the number of `%s`/`%d`/`%f`/`%x`/`%X` placeholders in `format` **exactly** — both too few and too many are a hard error, never silently tolerated. Lua and Squirrel both silently drop unused extra arguments; Python errors instead, and that's the one Zak follows here, for the same reason every other arity/bounds mismatch in the language already does (`WrongArgCount`, `IndexOutOfBounds`, `EmptyArray`, `DivisionByZero`, `NotAnInteger` are all hard errors, with no existing precedent anywhere for "silently tolerate the extra") — and unlike C/Lua/Squirrel's vararg-heritage argument lists, `args` is a plain `Array` whose length is trivially checkable up front, so there's no excuse not to.

Explicitly deferred, not forgotten: flags (`-`, `+`, `0`, `#`, space), width, precision — including for `%f`, whose whole "fixed decimal places" job is exactly what precision is for — and every directive beyond `%s`/`%d`/`%f`/`%x`/`%X`/`%%` (`%o`/`%e`/`%g`/`%c` and beyond). Real, evidence-backed features elsewhere — just not yet a need any Zak script has actually shown, per the same "small core, extended later" path the rest of this namespace already follows.

```
String.format("One %d and two %s", [1, "strings"])   -- "One 1 and two strings"
String.format("%d apples", [3.9])                      -- "3 apples" (truncated toward zero, not rounded)
String.format("%f meters", [3.14159])                  -- "3.14159 meters" (full value, no fixed decimal count yet)
String.format("%x / %X", [255, 255])                    -- "ff / FF"
String.format("%x", [-255])                             -- "-ff" (sign-prefixed, not two's-complement)
String.format("100%%", [])                              -- "100%" (no placeholders, so an empty array -- args is never optional)
String.format("%s and %s", ["a"])                      -- error: 2 placeholders, 1 argument
```

## Random

DeloresDev's real random-function API — `random`/`randomodds`/`randomfrom`, ranked against the full 49-file real game corpus (three functions cover ~99% of actual use; `randomseed`'s introspection form and the `FLIPCOIN` macro are skipped as genuinely unused there) — under one `Random` namespace, unconditional in a real program the same way `Math`/`String`/`Debug` are, absent from `runExpr` for the same reason those are.

Built directly on `elm/random`'s own real primitives (`Random.float`/`Random.uniform`/`Random.weighted`), not reimplemented from scratch — but the names below are Zak's own, not copied from `elm/random`'s naming: Zak calls its numeric type `"number"` (`type(1) == "number"`), never `"float"`, so this namespace says `Random.number` rather than something that would read as `Random.float` and leak Elm-internal vocabulary into Zak's own.

| Function | Description | Mutation / return |
|---|---|---|
| `Random.number(start, end)` | A random number in `[start, end]`, inclusive. Always a plain Zak `Number` — DeloresDev's real `random` returns an `int` or a `float` depending on its argument types, a distinction Zak's own `Number` has no room for. | read-only |
| `Random.pick(array)` | A random element of `array`, picked with equal probability. Errors (`EmptyArray`) on an empty `array`, the same as `Array.pop` does for the same degenerate input. | read-only |
| `Random.odds(p)` | `true` with probability `p`, `false` with probability `1 - p` — `p` is a plain 0.0–1.0 probability, not a weight or a ratio. `Random.odds(0.5)` is a fair coin flip; `Random.odds(0)`/`Random.odds(1)` are always `false`/`true`. | read-only |

```
Random.number(1, 10)          -- a number between 1 and 10
Random.number(0.0, 1.0)       -- a number between 0 and 1

let choices = ["a", "b", "c"]
Random.pick(choices)          -- "a", "b", or "c", each equally likely

Random.odds(0.75)             -- true 75% of the time, false 25% of the time
if Random.odds(0.5):
    ...                        -- a fair coin flip
end
```

DeloresDev's real `randomfrom` has two forms — variadic arguments (`randomfrom(a, b, c)`) or a single array/table — that collapse into one here: `Random.pick` only ever takes an array. A caller with loose values just wraps them: `Random.pick([a, b, c])` in place of `randomfrom(a, b, c)` — sidesteps building Zak's first true variadic native for a case a caller can always work around instead.

Every draw comes from one running `Random.Seed`, threaded through the interpreter's own `State` (`Zak.Runtime.State.randomSeed`) exactly the way `Array`/`Table` heap ids or `Thread`'s own scheduler counters already are — deterministic within one script (same sequence of calls, same sequence of results, every time) unless the embedding game reseeds it with real entropy itself. `Main.elm` does exactly that, once, at boot (`Zak.Interpreter.initialWorld` is pure and always starts from the same fixed seed, so real entropy has to come from outside it).

## Thread

Everything else on this page runs to completion the moment it's called — there's no way for a script to pause partway through and pick up again later. `Thread` is the one exception: it's how a script spawns an independent, *suspendable* thread, and how that thread (and only that thread) can actually pause itself — for a fixed amount of time, or until another thread finishes — and be resumed later, exactly where it left off. Confirmed against the real reference engine's own C++ source (ScummVM's `engines/twp`, a genuine reimplementation of this same lineage): a native call that *starts* something (walking, talking, a background thread) is always fire-and-continue, never blocking on its own; waiting for it to finish is always a second, separate, explicit call. Named in Zak's own snake_case, not the reference engine's original camelCase (`breakhere`/`breaktime`/`breakwhile*`, `startthread`) — see "Naming: `yield`, not `break`" below for why.

| Function | Description |
|---|---|
| `Thread.start(closure)` | Spawns `closure` (called with no arguments) as an independent thread. Returns the new thread's id (a `Number`) immediately — never blocks the caller, no matter what `closure` goes on to do. |
| `Thread.wait_for(seconds)` | Suspends the calling thread until at least `seconds` of elapsed tick time have passed. `seconds` may be fractional. |
| `Thread.join(thread_id)` | Suspends the calling thread until the thread named by `thread_id` (an id previously returned by `start`) is no longer running. An unknown or already-finished `thread_id` isn't an error — see "`join` on an unknown id" below. |
| `Thread.wait_while(predicate)` | Suspends the calling thread, calling `predicate()` (no arguments) once per tick, until it returns `false`. The generic "poll until a condition clears" primitive — see "`wait_while`: generic, not game-specific" below. |

No frame-counted, tick-based sibling to `wait_for` (the reference engine's `breakhere`'s own would-be port) — see "Decided: no tick-counted wait" below for why.

```
let log = { value = "" }

let worker_id = Thread.start(function():
    log.value = log.value ++ "A"        -- runs immediately, as part of start's own call
    Thread.wait_for(1.0)                -- suspends *this thread* for 1 second
    log.value = log.value ++ "B"        -- runs once a later tick resumes it
end)

log.value = log.value ++ "C"            -- runs right away -- start never blocks its caller

-- another thread waiting on the first one:
Thread.start(function():
    Thread.join(worker_id)
    log.value = log.value ++ "D"        -- only appended once worker_id has finished
end)
```

`Thread.wait_while` polls an arbitrary condition, once per tick, until it clears -- the generic form `join` (a fixed, built-in condition) is a special case of:

```
let door = { open = false }

Thread.start(function():
    Thread.wait_while(function(): return not door.open end)  -- re-checked every tick
    Actor.say_line(Delores, "Finally!")                       -- only once door.open becomes true
end)

Thread.start(function():
    Thread.wait_for(3.0)
    door.open = true                    -- the waiting thread above resumes on this tick
end)
```

Right after this script runs, `log.value` is `"AC"` — the spawned closure ran up to its own `wait_for` immediately, then the caller's own next statement ran right after, without waiting. `"B"` and `"D"` only appear later, once the embedding app has called `Zak.Interpreter.tick` enough times/enough elapsed seconds to satisfy each suspend condition.

**Only a thread can suspend at all — a plain script can't.** Calling `Thread.wait_for`/`join`/`wait_while` directly at a script's own top level (not from inside a `start`/`start_global`-spawned closure) is a `SuspendedNotAllowed` runtime error, not a silent no-op or an actual pause — mirrors the reference engine's own "the root VM can't suspend" rule. The same error is raised if one of these is called from anywhere that isn't a bare top-level statement inside that closure either — nested inside a `let`'s value expression, an `if` condition, or a callback passed to `Array.map`/`Array.filter`/`Array.foldl`/`Array.foldr` all hit this, since none of those positions have anywhere to preserve a pause. `wait_while`'s own suspend genuinely happens several call-frames deeper than `wait_for`/`join`'s (inside `wait_while`'s own body, not the statement that calls it) — confirmed this doesn't matter, the suspend-preserving mechanism is depth-agnostic, so `wait_while(...)` still only works as a bare top-level statement inside a spawned thread, the same as its two siblings. Only a bare call, on its own line, directly inside a spawned thread's own body, actually suspends:

```
-- errors: not inside a thread at all
Thread.wait_for(1.0)

Thread.start(function():
    -- errors too: nested inside a `let`, not a bare statement
    let x = Thread.wait_for(1.0)
end)

Thread.start(function():
    -- this is fine: a bare top-level call inside the spawned closure
    Thread.wait_for(1.0)
end)
```

**A spawned closure runs immediately, not lazily.** `Thread.start(closure)` calls `closure` synchronously, right there, as part of evaluating the `start(...)` call itself — up to its own first `wait_for`/`join` or all the way to completion if it never suspends — *before* `start` returns anything. It isn't deferred to "the next tick" the way a naive reading of "background thread" might suggest; only what comes *after* the first suspend point waits for a tick.

**`join` on an unknown id isn't an error.** A `thread_id` that's already finished, or was never a real thread id, simply means "that thread isn't running" — the call resolves the moment it's checked (functionally: immediately satisfied), rather than raising an error the way a wrong-typed argument would. `thread_id` still has to be a whole number, though — a fractional one is `NotAnInteger`, the same strictness `Array`'s own index arguments already have.

**`start`'s own `closure` argument still has to be callable.** Passing something that isn't a function (a `Number`, say) doesn't fail specially — it surfaces as the same `NotAFunction` error any other attempt to call a non-function would.

**`Thread` is unconditional in a real program, but not in `runExpr`.** Same split as `Math`/`String`/`print`/`type` (see this page's own intro) — always seeded by `run`/`initialWorld`/`runIncremental`, deliberately not by `runExpr`, which is meant for a single already-scoped expression rather than a full program.

**Thread only does anything useful through `run`'s `State`-preserving siblings.** `Zak.Interpreter.run` discards the `State` a spawned thread lives in the moment it returns — a script run this way that calls `Thread.start` spawns a thread that can never be resumed, silently, not as an error. Getting any use out of `Thread` at all means using `Zak.Interpreter.initialWorld` + `runIncremental` instead (the same pair `run` is itself built from, just without throwing the `State` away), and then calling `Zak.Interpreter.tick` yourself, repeatedly, threading the *same* returned `State` through each call — nothing resumes on its own without that.

### `wait_while`: generic, not game-specific

Real Dinky's own `breakwhile($a)` macro (`Dinky-Grammar.md:409`) expands to `while($a) { breaktime(0.5) }` — an arbitrary condition, re-evaluated every iteration, with a suspend in between. `Thread.wait_while(predicate)` is that same idiom, ported the only way a language with no macros and no expression-level laziness can: `$a`, an expression re-inlined verbatim on every pass, becomes `predicate`, a zero-argument closure the caller supplies and `wait_while` calls fresh each iteration (`function(): return Actor.is_walking(delores) end`, not `Actor.is_walking(delores)` evaluated once up front and frozen).

Deliberately does **not** attempt real Dinky's two *named* siblings, `breakwhilewalking`/`breakwhiletalking` (a `wait_while_walking(actor)`/`wait_while_talking(actor)` shorthand) — not because they're hard, but because of where they'd have to live. This project's own `Actor.is_walking`/`Actor.is_talking` are game-specific (`Engine.Actor`), while `Thread` is core language (`Zak.Thread`/`Zak.Interpreter`), and the natives-merge that combines a game's own natives with the language's own stdlib is a shallow, first-argument-wins `Dict.union` — two different sources have never shared one top-level namespace key in this codebase, and `Thread`/`Actor` genuinely can't both contribute to the same `"Thread"` table without new merge machinery neither exists nor is justified by this alone. `wait_while(predicate)` itself needs none of that — a predicate is just a value, no `Actor` knowledge required to call one — so it's the one piece that's actually core-language, and a script wanting the walking-specific shorthand today just writes `Thread.wait_while(function(): return Actor.is_walking(actor) end)` directly. An `Actor.wait_while_walking`-style convenience wrapper (under `Actor`, not `Thread`, for the reason above) is a real, deferred option once ported content shows that exact spelling earning its keep repeatedly — not designed further here, per this codebase's own "small, evidence-backed core" discipline.

**Changed (2026-10-20):** elm-zak now merges a host's namespace into a standard one of the same name, so the engine adds `Thread.wait_while_walking`, `wait_while_talking` and `wait_while_animating` itself, as Elm natives on host waits (`Engine.Actor.waitWhileNative`). They're on `Thread`, not `Actor`: what waits is the thread.

`Thread.wait_for(0)` is the poll interval inside `wait_while`'s own loop, not real Dinky's coarser 0.5s (`breakwhile($a)`'s own macro-expanded `breaktime(0.5)`) — confirmed `wait_for(0)` resumes on the very next tick (`elapsed + dt >= seconds` is immediately true once `seconds = 0`), matching the tighter, real per-tick cadence the reference engine's own native `breakwhilewalking`/`breakwhiletalking` presumably have, rather than the generic macro's own looser one — this project only has the one primitive, so it uses the tighter of the two rather than guessing at which real call sites wanted which.

**Removed (2026-10-08):** `start_global`. Threads now have owners instead (`design/Cutscene.md`, phase 1).

### Naming history: `break` → `yield` → `wait_for`/`join`

The reference engine calls these `breakhere`/`breaktime`/`breakwhile*` — inherited from the much older LucasArts SCUMM scripting tradition, where "break" meant "pause this script's time-slice," unrelated to loop control. Zak already uses `break`/`Break` for ordinary loop-exit, though, so keeping the reference name would mean the same word means two unrelated things in the same language. `yield` was chosen first while redesigning this — the conventional, unambiguous term for "suspend this coroutine/thread" in most modern languages (Python, C#, JS generators) — giving `yield_here`/`yield_time`/`yield_while_running`.

That didn't stick either: `yield_time`/`yield_while_running` were renamed again, to `wait_for`/`join` (see "Decided: `yield_time`/`yield_while_running` renamed to `wait_for`/`join`" below) once it turned out those read more directly than "yield" did for either one. No function in the current API is actually named `yield_*` any more — the "yield" step was a real, deliberate stage in getting here, not a dead end, but it's history now, not the current naming.

### Decided: no tick-counted wait

`yield_here(n)` (the would-be port of the reference engine's `breakhere`, a frame-counted "suspend for exactly `n` scheduler ticks" sibling to `wait_for`'s wall-clock wait) was dropped entirely rather than kept or renamed. Checked directly against the real DeloresDev `.dinky` source before deciding — `breakhere` is used **zero** times across all 49 files in the actual game, versus `breaktime` at 166 uses, `startthread` at 67, `breakwhiletalking` at 52, `breakwhileanimating` at 29, `breakwhilewalking` at 24, `startglobalthread` at 6, `breakwhilesound` at 3. Real precedent didn't support a tick-counted wait earning its keep as a separate primitive at all, so `Thread.wait_for(seconds)` alone covers every real "wait" case this reference material actually shows — nothing else in `Thread` was implemented on spec without a concrete precedent like this backing it up, and this one didn't have one.

Incidentally, several real `breaktime` calls in that same corpus pass **two** arguments — `breaktime(0.05, 0.2)`, `breaktime(speed, speed * 2)` — reading as a `(min, max)` random-range overload, not just `breaktime(seconds)`. `Thread.wait_for` doesn't support that yet (single argument only); noted here as a real, evidenced feature to revisit if it turns out to matter, not acted on now.

### Decided: `Threading` renamed to `Thread`

The namespace itself was `Threading` through the rest of this redesign, then renamed to `Thread` — more concise, and reads better at each call site (`Thread.start(...)`, `Thread.join(...)`) than `Threading.*` did. This is a pure rename: `Zak.Threading` (the Elm module) is now `Zak.Thread`, and every call site (this page's own examples included) moved from `Threading.*` to `Thread.*` — nothing about what any function does changed.

### Decided: `start_thread`/`start_global_thread`/`yield_time`/`yield_while_running` renamed to `start`/`start_global`/`wait_for`/`join`

All four function names shortened/clarified in one pass, following straight on from the `Threading` → `Thread` namespace rename above: `start_thread`/`start_global_thread` dropped their now-redundant `_thread` suffix once they read as `Thread.start(...)`/`Thread.start_global(...)` — the namespace already says "thread," repeating it in the function name added nothing. `yield_time`/`yield_while_running` became `wait_for`/`join`: `wait_for(seconds)` reads directly as "wait for this many seconds," and `join(thread_id)` matches Python's own `Thread.join()` — "wait for this thread to finish" is exactly what `join` conventionally means, and it's shorter than what it replaced. Every one of these is a rename only — nothing about what any function does changed, matching the namespace rename right before it.

### Decided: `Thread.stop(thread_id)`, not `Thread.kill`

Added as `stop`, matching DeloresDev's `stopthread`, rather than the `kill` floated earlier. It removes a *waiting* thread from the scheduler: it never resumes, can't be restarted, and anything `join`ing on it is released. An unknown or finished id does nothing, the same softening `join` has.

Stopping the thread that's currently running (the caller itself, or a thread further up the call chain) is a no-op, by choice: making it halt on the spot would need the interpreter to track the running thread and a new "stopped" wait condition threaded through `start` and `tick`. A thread ends itself by returning from its closure instead. The only scheduler change is `tick` skipping a thread that another thread stopped earlier in the same pass. **Changed (2026-10-20, in elm-zak):** a thread is now registered from its first instruction, so stopping the running thread counts: it ends at its next wait (`design/Cutscene.md`, phase 4).

The namespace now reads as `Thread.start(...)` / `Thread.start_global(...)` / `Thread.wait_for(...)` / `Thread.join(...)` / `Thread.stop(...)` end to end.
