# Zak built-in functions

All the functions follow the snake_case convention and when it makes sense they are grouped into a record, like `Math`, `Array` and so on.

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