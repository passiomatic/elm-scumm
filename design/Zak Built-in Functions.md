# Zak built-in functions

All the functions follow the snake_case convention and when it makes sense they are grouped into a record, like `Math`, `Array` and so on.

Everything on this page is always available, in every Zak program, regardless of what (if anything) the embedding game wires up itself — the same way `true`/`false`/`nil` always are. This is part of the language, not something a game opts into the way a game-specific function (a hypothetical `walk_to`, say) would be. (Implementation-wise: `Zak.Stdlib.run`/`runExpr`, not `Zak.Interpreter.run`/`runExpr` directly, is what guarantees this.)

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

Every function below follows one rule for whether it mutates (see "Arrays" in the language reference for the full explanation): a **targeted edit** — you already know exactly what's changing, a slot or an appended value — mutates `array` directly, so every other reference to the same array sees the change; a **whole-collection derivation** — computed via a caller-supplied function over every element — never mutates, and always returns a new value instead. None of these get a `!` suffix: there's no plain/mutating pair to disambiguate for any of them, only ever one behavior per function.

`get`/`set` are bounds-checked: `index` must be `0 <= index < length(array)` — a negative or too-high `index` is an error, not `nil`.

| Function | Description | Mutation / return |
|---|---|---|
| `Array.length(array)` | Number of elements in `array`. | read-only |
| `Array.empty?(array)` | True if `array` has no elements. | read-only |
| `Array.get(index, array)` | Element at `index` (0-based). | read-only |
| `Array.set(index, value, array)` | Sets `index` to `value`. | mutates `array`; returns `array` |
| `Array.push(value, array)` | Appends `value` to the end of `array`. | mutates `array`, growing it by one; returns `array` |
| `Array.member?(value, array)` | True if `value` is present anywhere in `array`. | read-only |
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
Array.member?(2, a)          -- true

Array.set(0, 99, a)           -- a is now [99, 2, 3]
Array.push(4, a)              -- a is now [99, 2, 3, 4]

Array.map(function(x): return x * 2 end, a)              -- [198, 4, 6, 8]; a unchanged
Array.filter(function(x): return x > 2 end, a)            -- [99, 3, 4]; a unchanged
Array.foldl(function(x, acc): return acc + x end, 0, a)   -- 108

Array.range(3, 6)            -- [3, 4, 5, 6]
Array.range(3, 3)            -- [3]
Array.range(6, 3)            -- []
```

## Record

Dot syntax (`record.field`, `record.field = value`) already covers reading and writing a field — see "Records" in the language reference. `Record.get`/`Record.set` exist only for the one thing dot syntax structurally can't do: a field name that's a runtime value rather than a literal identifier, e.g. `Record.get(field_name_variable, actor)`. Behavior-wise they're not a different pair of rules, just a callable spelling of the same two operations: `Record.get` errors if the field doesn't exist, same as reading `record.field` does; `Record.set` always mutates in place, creating the field if it's missing, same as assigning `record.field = value` does — the same targeted-edit-mutates rule `Array.set`/`Array.push` follow.

| Function | Description | Mutation / return |
|---|---|---|
| `Record.get(name, record)` | Value of the field named `name` (a `String`) on `record`. | read-only |
| `Record.set(name, value, record)` | Sets the field named `name` to `value`, creating it if it doesn't already exist. | mutates `record`; returns `record` |

## print

Unlike everything else on this page, `print` isn't grouped into a namespace — it's a bare global, `print(value)`, not `Something.print(value)`. It doesn't belong to any particular category, and every language Zak already draws from that has an equivalent at all (Squirrel, Python, Ruby, Lua) exposes it as a bare global too.

| Function | Description | Mutation / return |
|---|---|---|
| `print(value)` | Prints `value` (a `String` — no other type is accepted yet). | read-only; returns `nil` |

```
print("Hi there!")
```

**Currently implemented with Elm's `Debug.log`, a temporary stand-in, not a finished design.** `Debug.log` can't survive an optimized build — `elm make --optimize` is a hard compile error on any code that still contains it — so this needs replacing before Zak ships in a real game. It also stands in for a bigger, still-unsolved problem: every native function is a pure transformation of interpreter state with no channel to communicate anything to the outside world (the embedding game, a console, a UI); `print` is the first built-in that actually wants to *do* something external rather than compute a value, and game-specific natives like `walk_to`/`say_line` (see `design/Overview.md`) will eventually hit the same wall.

```
let r = { x = 1 }
Record.get("x", r)         -- 1
Record.set("x", 99, r)     -- r is now { x = 99 }
Record.set("y", 2, r)      -- r is now { x = 99, y = 2 }
```