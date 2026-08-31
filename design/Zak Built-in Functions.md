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

`get`/`set`/`set!` are bounds-checked: `index` must be `0 <= index < length(array)` — a negative or too-high `index` is an error, not `nil`.

| Function | Description |
|---|---|
| `Array.length(array)` | Number of elements in `array`. |
| `Array.empty?(array)` | True if `array` has no elements. |
| `Array.get(index, array)` | Element at `index` (0-based). |
| `Array.set(index, value, array)` | Returns a new array with `value` at `index` — `array` itself is left unchanged. |
| `Array.member?(value, array)` | True if `value` is present anywhere in `array`. |

Mutating, in place — a trailing `!` means the function changes its argument directly instead of returning a new one (see "Identifiers and reserved words" in the language reference):

| Function | Description |
|---|---|
| `Array.set!(index, value, array)` | Like `Array.set`, but changes `array` directly — every other reference to the same array sees the change too. |

```
let a = [1, 2, 3]
Array.length(a)              -- 3
Array.empty?(a)               -- false
Array.get(1, a)               -- 2
Array.member?(2, a)          -- true

let b = Array.set(0, 99, a)  -- a is still [1, 2, 3]; b is [99, 2, 3]
Array.set!(0, 99, a)          -- a is now [99, 2, 3]
```