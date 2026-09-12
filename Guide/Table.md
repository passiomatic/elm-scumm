# Table

Named-field collections. A table is a reference, not a plain value, the same as an array. Dot syntax (`table.field`, `table.field = value`) already covers reading and writing a field for most cases — the functions below are a callable spelling of the same two operations, needed when the field name itself is a runtime value rather than a literal identifier.

## Table.get(name, table)

Value of the field named `name` (a `String`) on `table`. Errors if the field doesn't exist, same as reading `table.name` would.

```
let r = { x = 1 }
Table.get("x", r)   -- 1
```

## Table.get_default(name, default, table)

Like `Table.get`, but returns `default` instead of erroring if `name` isn't present.

```
let r = { x = 1 }
Table.get_default("x", 0, r)   -- 1
Table.get_default("z", 0, r)   -- 0 (no "z" field, so the default)
```

## Table.set(name, value, table)

Sets the field named `name` to `value`, creating it if it doesn't already exist.

```
let r = { x = 1 }
Table.set("x", 99, r)   -- r is now { x = 99 }
Table.set("y", 2, r)    -- r is now { x = 99, y = 2 }
```

## Table.member?(name, table)

True if `table` has a field named `name`. The only way to test for a field's presence without risking the error `get`/dot access would raise for a missing one.

```
let r = { x = 1 }
Table.member?("x", r)   -- true
Table.member?("z", r)   -- false
```

## Table.clone(table)

A new table with the same fields as `table` — a shallow copy, same semantics as `Array.clone`. Top-level fields are independent afterward, but a nested array/table inside is still the *same* one, shared by reference.

```
let r = { x = 1 }
let s = Table.clone(r)
Table.set("x", 99, s)
r   -- { x = 1 }, unaffected

let inner = { y = 1 }
let t = { nested = inner }
let u = Table.clone(t)
Table.set("y", 99, Table.get("nested", u))
t   -- { nested = { y = 99 } } — the nested table was shared, not copied
```
