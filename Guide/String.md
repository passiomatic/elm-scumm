# String

String inspection and formatting. Every function here is pure — none of them mutate their argument, since a string has no identity to mutate in the first place.

## String.from(value)

`value`'s display form, as a `String`. Accepts any type.

| Value | Result |
|---|---|
| `String` | itself, unquoted |
| `Number` | e.g. `String.from(99)` is `"99"`, not `"99.0"` |
| `Bool` | `"true"` / `"false"` |
| `Nil` | `"nil"` |
| `Array` / `Table` / a function | a fixed placeholder: `"<array>"`, `"<table>"`, `"<function>"` |

```
let shots = 99
"I have " ++ String.from(shots) ++ " shots left"   -- "I have 99 shots left"
```

## String.length(string)

Number of characters in `string`.

```
String.length("hello")   -- 5
```

## String.empty?(string)

True if `string` has no characters.

```
String.empty?("")   -- true
String.empty?("hi")  -- false
```

## String.reverse(string)

`string`, reversed.

```
String.reverse("hello")   -- "olleh"
```

## String.replace(string, needle, replacement)

`string`, with every occurrence of `needle` swapped for `replacement`.

```
String.replace("banana", "a", "o")   -- "bonono"
```

## String.append(a, b)

`a`, with `b` appended — a callable spelling of `a ++ b`, useful when concatenation needs to be passed around as a function value (e.g. to `Array.foldr`).

```
String.append("foo", "bar")   -- "foobar", same as "foo" ++ "bar"
```

## String.format(format, args)

Substitutes each `%s`/`%d`/`%f`/`%x`/`%X`/`%%` in `format`, in order, with values from `args` (an `Array`). `args`' length must equal the number of placeholders exactly — both too few and too many are an error.

| Directive | Behavior |
|---|---|
| `%s` | Accepts any value, converted to its display form (same as `String.from`). |
| `%d` | Accepts a `Number`. A fractional value is truncated toward zero, not rounded. |
| `%f` | Accepts a `Number`, shown with its full value (no fixed decimal-place count yet). |
| `%x` / `%X` | Accepts a `Number` — lowercase/uppercase hex, truncated toward zero like `%d`. A negative value is sign-prefixed (`"-ff"`), not shown as a fixed-width two's-complement pattern the way C/Squirrel/Lua's own `%x` would. |
| `%%` | A literal `%` in the output. Consumes no argument. |

```
String.format("One %d and two %s", [1, "strings"])   -- "One 1 and two strings"
String.format("%d apples", [3.9])                     -- "3 apples" (truncated toward zero)
String.format("%f meters", [3.14159])                 -- "3.14159 meters"
String.format("%x / %X", [255, 255])                  -- "ff / FF"
String.format("%x", [-255])                           -- "-ff" (sign-prefixed, not two's-complement)
String.format("100%%", [])                            -- "100%"
```
