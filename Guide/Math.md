# Math

Trigonometry, rounding, and the constant `pi`.

## Math.pi

Pi, as a `Number`. A constant, not a function — write `Math.pi`, not `Math.pi()`.

```
Math.pi   -- 3.14159265358979
```

## Math.cos(x)

Cosine of angle `x`, in radians.

```
Math.cos(Math.pi / 3)   -- 0.5
```

## Math.sin(x)

Sine of angle `x`, in radians.

```
Math.sin(0)   -- 0
```

## Math.tan(x)

Tangent of angle `x`, in radians.

```
Math.tan(0)   -- 0
```

## Math.acos(x)

Inverse cosine of `x`, in radians.

```
Math.acos(1)   -- 0
```

## Math.asin(x)

Inverse sine of `x`, in radians.

```
Math.asin(0)   -- 0
```

## Math.atan(x)

Inverse tangent of the ratio `x`, in radians. Only returns angles in a half-circle range — use `Math.atan2` for the angle to a point in the full circle.

```
Math.atan(1)   -- 0.785... (45 degrees)
```

## Math.atan2(y, x)

Angle, in radians, to the point `(x, y)` — full-circle range. Note the argument order: `y` comes first.

```
Math.atan2(1, 1)   -- 0.785... (45 degrees)
```

## Math.round(x)

Rounds `x` to the nearest whole number. Ties round up, toward positive infinity.

```
Math.round(1.5)    -- 2
Math.round(-1.5)   -- -1
```

## Math.abs(x)

Absolute value of `x`.

```
Math.abs(-4)   -- 4
```
