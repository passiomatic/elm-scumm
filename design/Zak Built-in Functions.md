# Zak built-in functions

All the functions follow the snake_case convention and when it makes sense they are grouped into a record, like `Math`, `Array` and so on.

Everything on this page is always available in a real Zak program, regardless of what (if anything) the embedding game wires up itself — the same way `true`/`false`/`nil` always are. This is part of the language, not something a game opts into the way a game-specific function (a hypothetical `walk_to`, say) would be. (Implementation-wise: `Zak.Interpreter.run`/`initialWorld`/`runIncremental` guarantee this automatically. `Array`/`Record` are the one exception guaranteed everywhere, including `Zak.Interpreter.runExpr` — a real technical necessity, not a preference, since `.field`/`[index]` syntax shares their implementation. `runExpr`, meant for evaluating a single already-scoped expression rather than a full program, deliberately does *not* auto-include `Math`/`String`/`print`/`type` — a caller that wants them there can still pass them in explicitly.)

## Math

| Function | Description |
|---|---|
| `Math.pi` | Pi. A constant, not a function — write `Math.pi`, not `Math.pi()`. |
| `Math.cos(x)` | Cosine of angle `x`, in radians. |
| `Math.sin(x)` | Sine of angle `x`, in radians. |
| `Math.tan(x)` | Tangent of angle `x`, in radians. |
| `Math.acos(x)` | Inverse cosine, in radians. |
| `Math.asin(x)` | Inverse sine, in radians. |
| `Math.atan(x)` | Inverse tangent of the ratio `x`, in radians. Only returns angles in a half-circle range; use `Math.atan2` for the angle to a point. |
| `Math.atan2(y, x)` | Angle, in radians, to the point `(x, y)` — full-circle range. Note the argument order: `y` comes first. |
| `Math.round(x)` | Rounds `x` to the nearest whole number. Ties round up (toward positive infinity): `Math.round(1.5) == 2`, `Math.round(-1.5) == -1`. |
| `Math.abs(x)` | Absolute value of `x`. |

```
Math.cos(Math.pi / 3)   -- 0.5
Math.atan2(1, 1)        -- 0.785... (45 degrees)
Math.round(1.5)         -- 2
Math.round(-1.5)        -- -1
Math.abs(-4)            -- 4
```

## Array

Every function below follows one rule for whether it mutates (see "Arrays" in the language reference for the full explanation): a **targeted edit** — you already know exactly what's changing, a slot, an appended value, or the last element — mutates `array` directly, so every other reference to the same array sees the change; a **whole-collection derivation** — computed via a caller-supplied function over every element — never mutates, and always returns a new value instead. None of these get a `!` suffix: there's no plain/mutating pair to disambiguate for any of them, only ever one behavior per function. `Array.pop` is a targeted edit that *returns the removed value instead of the array* — the one place this table's return value doesn't follow the "mutators return the array itself" pattern `set`/`push` use, matching real precedent (JS, Python, Ruby, Lua, and Squirrel's own `pop` all return the popped element, not the container).

`get`/`set` are bounds-checked: `index` must be `0 <= index < length(array)` — a negative or too-high `index` is an error, not `nil`. `index` must also be a whole number — `2.0` is fine (indistinguishable from `2`, since Zak has only one `Number` type), but a genuinely fractional value like `2.5` is an error rather than being silently rounded or truncated to a neighboring slot, the same way an out-of-bounds index is an error rather than clamping.

| Function | Description | Mutation / return |
|---|---|---|
| `Array.length(array)` | Number of elements in `array`. | read-only |
| `Array.empty?(array)` | True if `array` has no elements. | read-only |
| `Array.get(index, array)` | Element at `index` (0-based). | read-only |
| `Array.get_default(index, default, array)` | Like `Array.get`, but `default` instead of erroring if `index` is out of range. A non-integer `index`, or a non-`Array` `array`, is still a hard error — only an out-of-range index is softened. | read-only |
| `Array.set(index, value, array)` | Sets `index` to `value`. | mutates `array`; returns `array` |
| `Array.push(value, array)` | Appends `value` to the end of `array`. | mutates `array`, growing it by one; returns `array` |
| `Array.pop(array)` | Removes and returns the last element of `array`. An empty `array` is currently an error, not `nil` — an open point, not a settled decision (see the language reference's "Arrays" section). | mutates `array`, shrinking it by one; returns **the removed value**, not `array` |
| `Array.member?(value, array)` | True if `value` is present anywhere in `array`. Note this checks *element contents*, not an index — the `Record` counterpart, `Record.member?(name, record)`, checks a field *name* instead, the same way Python's `in` checks values on a list but keys on a dict. | read-only |
| `Array.map(fn, array)` | A new array with `fn(element)` in place of every element. | pure; returns a new array, same length |
| `Array.indexed_map(fn, array)` | Like `map`, but `fn` also receives each element's index: `fn(index, element)`. | pure; returns a new array, same length |
| `Array.filter(predicate, array)` | A new array holding only the elements where `predicate(element)` is `true`. | pure; returns a new array |
| `Array.foldl(fn, initial, array)` | Reduces `array` to a single value, left to right: `fn(element, accumulator)`, starting from `initial`. | pure; returns a value, not necessarily an array |
| `Array.foldr(fn, initial, array)` | Like `foldl`, but right to left. | pure; returns a value, not necessarily an array |
| `Array.range(lo, hi)` | A new array of consecutive integers from `lo` to `hi`, inclusive of both. | pure; returns a new array |

`Array.range` doesn't fit the mutate/derive split above — there's no existing array to edit or derive from, it's a constructor. It's empty, not an error, when `lo > hi` (`Array.range(6, 3) == []`), matching Elm's own `List.range` exactly.

```
let a = [1, 2, 3]
Array.length(a)              -- 3
Array.empty?(a)               -- false
Array.get(1, a)               -- 2
Array.get_default(1, 0, a)   -- 2
Array.get_default(9, 0, a)   -- 0 (index 9 is out of range, so the default)
Array.member?(2, a)          -- true

Array.set(0, 99, a)           -- a is now [99, 2, 3]
Array.push(4, a)              -- a is now [99, 2, 3, 4]
Array.pop(a)                  -- 4; a is now [99, 2, 3]

Array.map(function(x): return x * 2 end, a)              -- [198, 4, 6, 8]; a unchanged
Array.filter(function(x): return x > 2 end, a)            -- [99, 3, 4]; a unchanged
Array.foldl(function(x, acc): return acc + x end, 0, a)   -- 108

Array.range(3, 6)            -- [3, 4, 5, 6]
Array.range(3, 3)            -- [3]
Array.range(6, 3)            -- []
```

## Record

Dot syntax (`record.field`, `record.field = value`) already covers reading and writing a field — see "Records" in the language reference. `Record.get`/`Record.set` exist only for the one thing dot syntax structurally can't do: a field name that's a runtime value rather than a literal identifier, e.g. `Record.get(field_name_variable, actor)`. Behavior-wise they're not a different pair of rules, just a callable spelling of the same two operations: `Record.get` errors if the field doesn't exist, same as reading `record.field` does; `Record.set` always mutates in place, creating the field if it's missing, same as assigning `record.field = value` does — the same targeted-edit-mutates rule `Array.set`/`Array.push` follow.

`member?`/`get_default` exist for the opposite reason — not a computed field name, but a way to avoid the hard error a missing field otherwise raises (see "No null-safe/optional field access" in `design/Zak Language Implementation.md`). Zak has no exception handling, so `Record.get`/dot access erroring on a missing field is otherwise impossible to probe for or recover from at all. Kept in lockstep with `Array`'s own `member?`/`get_default` rather than only fixing this on one side — see `Array`'s own note above for why `member?` means something slightly different per container (values for `Array`, field names for `Record`) without it being an inconsistency.

| Function | Description | Mutation / return |
|---|---|---|
| `Record.get(name, record)` | Value of the field named `name` (a `String`) on `record`. | read-only |
| `Record.get_default(name, default, record)` | Like `Record.get`, but `default` instead of erroring if `name` isn't present. A non-`Record` `record` is still a hard error — only a missing field is softened. | read-only |
| `Record.set(name, value, record)` | Sets the field named `name` to `value`, creating it if it doesn't already exist. | mutates `record`; returns `record` |
| `Record.member?(name, record)` | True if `record` has a field named `name`. The only way to test for a field's presence without risking the error `get`/dot access would raise for a missing one. | read-only |

```
let r = { x = 1 }
Record.get("x", r)              -- 1
Record.set("x", 99, r)          -- r is now { x = 99 }
Record.set("y", 2, r)           -- r is now { x = 99, y = 2 }
Record.member?("y", r)          -- true
Record.member?("z", r)          -- false
Record.get_default("z", 0, r)   -- 0 (no "z" field, so the default)
```

## Global functions

Unlike everything else on this page, these aren't grouped into a namespace — they're bare globals, `print(value)`/`type(value)`, not `Something.print(value)`. Neither belongs to any particular category the way `Math`/`Array`/`Record`/`String` do, and every language Zak already draws from that has an equivalent of either exposes it as a bare global too (Squirrel, Python, Ruby, Lua for `print`; Squirrel and Lua, verified against their real source, for `type`). More functions will likely join this group over time as they turn out not to fit any namespace either.

| Function | Description | Mutation / return |
|---|---|---|
| `print(value)` | Prints `value` (a `String` — no other type is accepted yet). | read-only; returns `nil` |
| `type(value)` | The name of `value`'s runtime type, as a lowercase `String`: `"string"`, `"number"`, `"bool"`, `"nil"`, `"array"`, `"record"`, `"function"`. | read-only |

```
print("Hi there!")

let value = "I'm a string"
if type(value) == "string":
    ...
end
```

`type` is the only way a script can inspect a value's runtime type at all — Zak has no exception handling, so there's no way to probe for it indirectly either. It's lowercase even though this page's `TypeError` messages elsewhere capitalize these same names ("expected Array, got Number") — a deliberate difference in register, not an inconsistency: those read like sentence fragments, `type(value)` returns a token meant for direct `==` comparison against a string literal, matching Lua's `type`/Squirrel's `type` convention exactly. One deliberate divergence from both: `"record"`, not `"table"` — Lua and Squirrel both call their closest equivalent a table because that's genuinely what their own language calls it, but Zak chose a different name for that concept from the very start of this design, so `type` says what Zak itself calls the thing.

**`print` is currently implemented with Elm's `Debug.log`, a temporary stand-in, not a finished design.** `Debug.log` can't survive an optimized build — `elm make --optimize` is a hard compile error on any code that still contains it — so this needs replacing before Zak ships in a real game. It also stands in for a bigger, still-unsolved problem: every native function is a pure transformation of interpreter state with no channel to communicate anything to the outside world (the embedding game, a console, a UI); `print` is the first built-in that actually wants to *do* something external rather than compute a value, and game-specific natives like `walk_to`/`say_line` (see `design/Overview.md`) will eventually hit the same wall. `type`, by contrast, is pure — no such compromise needed.

## String

A namespace for string-related functions. `from` was the seed of it; `length`, `empty?`, `reverse`, `replace`, and `append` are its first real *manipulation* functions — Zak's counterparts to Elm's `String.length`/`String.isEmpty`/`String.reverse`/`String.replace`/`String.append` — added the same "small, evidence-backed core, extended later" way `Array`'s own build-out already followed.

Every function below is pure, with no mutating form and no `!` suffix for any of them — not a per-function naming choice, but because a `String` has no identity to mutate in the first place: unlike `Array`/`Record`, a `String` value carries its own contents directly rather than referencing a shared, mutable heap cell (see "Strings" in the language reference). The mutate-vs-derive question "Arrays" describes simply doesn't arise here.

| Function | Description | Mutation / return |
|---|---|---|
| `String.from(value)` | `value`'s display string. Accepts any type — there's a representation for every one, so the only possible error is calling it with the wrong number of arguments. | read-only |
| `String.length(string)` | Number of characters in `string`. Counts UTF-16 code units, not user-perceived characters: an astral-plane character (most emoji) is stored as a surrogate pair and counts as 2 — inherited directly from Elm's own `String.length`, not adjusted for here. | read-only |
| `String.empty?(string)` | True if `string` has no characters. Naming matches `Array.empty?` exactly — no `is_`/`has_` prefix. | read-only |
| `String.reverse(string)` | `string`, reversed. Inherited directly from Elm's own `String.reverse`: surrogate-pair aware (an emoji reverses as one whole unit, not two swapped halves), but not grapheme-cluster aware (a base character plus a separate combining-diacritic code point can still come back scrambled). | pure; returns a new string |
| `String.replace(needle, replacement, string)` | `string`, with every occurrence of `needle` swapped for `replacement`. Argument order matches `Array.get_default`/`Record.get_default`: operands first, the string being operated on last. | pure; returns a new string |
| `String.append(a, b)` | `a`, with `b` appended. A callable spelling of `a ++ b` — its main reason to exist is that Zak operators aren't reified as callable values, so this is the one way to pass string-concatenation as a function argument, e.g. `Array.foldr(String.append, "", list_of_strings)` (note: `foldr`, not `foldl` — `foldl`'s `fn(element, accumulator)` order builds the result backwards). | pure; returns a new string |

An empty `needle` in `String.replace` is deliberately **not** a special case: `String.replace("", "-", "abc")` returns `"a-b-c"`, inserting `replacement` between every character, exactly matching Elm's own `String.replace` (built from `join after (split before string)`, and from JS's own `"abc".split("")` underneath that). Surprising on first read, but this is a real, deterministic value, not a corrupted or undefined one — unlike a zero divisor or an empty-array `pop`, which *are* hard errors — so it stays in the same "inherited from Elm, documented rather than guarded against" bucket as `Math.round`'s tie-breaking or `Array.range`'s `lo > hi` case, rather than the "hard error on a degenerate input" bucket those two are in.

```
String.length("hello")               -- 5
String.empty?("")                    -- true
String.reverse("hello")              -- "olleh"
String.replace("a", "o", "banana")   -- "bonono"
String.replace("", "-", "abc")       -- "a-b-c" (a replacement between every character, not one at each end)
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
| `Array` / `Record` / a function | a fixed placeholder (`"<array>"`, `"<record>"`, `"<function>"`) — deliberately **not** a recursive, field-by-field rendering |

That last row is a deliberate scope limit, not an oversight: a Zak array or record can hold a reference to itself (`Array.push(a, a)`), so a naive recursive printer risks looping forever on a cycle. Solving that safely is a real, separate problem, left for whenever a script actually needs deep printing rather than being solved prematurely as a side effect of this.

Unlike `print`, `String.from` needs no `Debug.*` stand-in and no side-effect channel at all — converting a `Value` to a `String` is pure, so it's a plain, permanent, hand-written formatter, safe under `elm make --optimize` from the start.
