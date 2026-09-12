# Array

Fixed-shape, ordered collections. An array is a reference, not a plain value — passing one to a function, or storing one in a `let`, never copies it.

Every function below follows one rule for whether it mutates: a function that edits one specific part of the array (a slot, an appended value, the last element) mutates it directly, so every other reference to the same array sees the change. A function that derives a whole new array from the existing one (`map`, `filter`, `foldl`, `foldr`) never mutates — it always returns a new value instead.

`get`/`set` are bounds-checked: `index` must be `0 <= index < length(array)`. `index` must also be a whole number.

## Array.length(array)

Number of elements in `array`.

```
Array.length([1, 2, 3])   -- 3
```

## Array.empty?(array)

True if `array` has no elements.

```
Array.empty?([1, 2, 3])   -- false
Array.empty?([])          -- true
```

## Array.get(index, array)

Element at `index` (0-based). Errors if `index` is out of range or not a whole number.

```
Array.get(1, [1, 2, 3])   -- 2
```

## Array.get_default(index, default, array)

Like `Array.get`, but returns `default` instead of erroring if `index` is out of range. An `index` that isn't a whole number is still a hard error — only an out-of-range index is softened.

```
Array.get_default(1, 0, [1, 2, 3])   -- 2
Array.get_default(9, 0, [1, 2, 3])   -- 0 (index 9 is out of range, so the default)
```

## Array.set(index, value, array)

Sets `index` to `value`.

```
let a = [1, 2, 3]
Array.set(0, 99, a)   -- a is now [99, 2, 3]
```

## Array.push(value, array)

Appends `value` to the end of `array`.

```
let a = [1, 2, 3]
Array.push(4, a)   -- a is now [1, 2, 3, 4]
```

## Array.append(other, array)

Appends every element of `other` to the end of `array`, in order, mutating `array`. `other` itself is left untouched. Note the order: the array being mutated is last, matching `Array.push`/`Array.set` — not first, the way `String.append(a, b)` might suggest.

```
let a = [1, 2]
Array.append([3, 4], a)   -- a is now [1, 2, 3, 4]
```

## Array.pop(array)

Removes and returns the last element of `array`. An empty `array` is an error, not `nil`.

```
let a = [1, 2, 3]
Array.pop(a)   -- 3; a is now [1, 2]
```

## Array.member?(value, array)

True if `value` is present anywhere in `array`.

```
Array.member?(2, [1, 2, 3])   -- true
Array.member?(9, [1, 2, 3])   -- false
```

## Array.clone(array)

A new array with the same elements as `array` — a shallow copy. Top-level elements are independent afterward, but a nested array/table inside is still the *same* one, shared by reference.

```
let a = [1, 2, 3]
let b = Array.clone(a)
Array.set(0, 99, b)
a   -- [1, 2, 3], unaffected

let inner = [1]
let c = [inner]
let d = Array.clone(c)
Array.set(0, 99, Array.get(0, d))
c   -- [[99]] — the nested array was shared, not copied
```

## Array.map(fn, array)

A new array with `fn(element)` in place of every element. `array` itself is unchanged.

```
Array.map(function(x): return x * 2 end, [1, 2, 3])   -- [2, 4, 6]
```

## Array.indexed_map(fn, array)

Like `map`, but `fn` also receives each element's index: `fn(index, element)`.

```
Array.indexed_map(function(i, x): return i * x end, [1, 2, 3])   -- [0, 2, 6]
```

## Array.filter(predicate, array)

A new array holding only the elements where `predicate(element)` is `true`.

```
Array.filter(function(x): return x > 1 end, [1, 2, 3])   -- [2, 3]
```

## Array.foldl(fn, initial, array)

Reduces `array` to a single value, left to right: `fn(element, accumulator)`, starting from `initial`.

```
Array.foldl(function(x, acc): return acc + x end, 0, [1, 2, 3])   -- 6
```

## Array.foldr(fn, initial, array)

Like `foldl`, but right to left — the direction matters whenever `fn` isn't commutative.

```
Array.foldr(String.append, "", ["a", "b", "c"])   -- "abc"
Array.foldl(String.append, "", ["a", "b", "c"])   -- "cba"
```

## Array.range(lo, hi)

A new array of consecutive integers from `lo` to `hi`, inclusive of both. Empty, not an error, when `lo > hi`.

```
Array.range(3, 6)   -- [3, 4, 5, 6]
Array.range(6, 3)   -- []
```
