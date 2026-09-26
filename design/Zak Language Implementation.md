# Zak language reference

**Zak** (named after Zak McKracken) is a small, dynamically-typed scripting language used to script game logic: what happens when a player looks at, uses, or talks to something, how a scene reacts, how state changes over time. 

Scripts are plain text, parsed once at startup, and evaluated at runtime — there is no separate compile step and no static type checker. Values carry their own type at runtime, and most operations are checked as they execute rather than in advance.

This manual describes the language itself: its types, operators, bindings, and control flow. Game-specific concepts (scenes, actors, verbs, built-in game functions) only show up here as flavor for examples — they are not part of the language proper.

## Design guidelines

Zak language aims to stay small and focused on its task: script game logic, being embeddable in Elm, and leverage its standard library as much as possible.

These goals dictate a few design decisions:
* When possible prefer a built-in function in place of an yet-another-operator or some exotic special syntax.
* Follow the rule "zero, one or infinity", That is, either forbid a thing, allow exactly _one_ occurence, or allow unlimited occurences.
* Follow the Zen of Python: "Explicit is better than implicit"
* Avoid surprising behavior: if a construct/approach/sematics is widely used in other languages follow the same behavior in Zak as well.
* Avoid operators proliferation: non-obvious operators may save a few keystrokes while coding but they need to be documented accurately and kept in mind constantly.
* Avoid to create a special syntax to cover an obscure corner case.

## Statements vs expressions

The language has an explicit split between **statements** and **expressions**.

A statement is run for what it *does*, not for a value it hands back — nothing in the language ever takes the "result" of a statement and uses it, because a statement doesn't produce one. It only advances control flow, binds or mutates a name, or runs for its side effect. `let`, `if`, `while`, `return`, and assignment are all statements. A sequence of statements is called a *block*.

An expression evaluates to a value, and is the only thing valid wherever a value is required: the right-hand side of an assignment, an `if`/`while` condition, an operand of a comparison, an argument to a function call. Literals, name reads, function calls, table and function literals, and arithmetic/comparison/logical expressions are all expressions.

A statement can never appear where an expression is required. For example, you cannot write `x = (if some_condition: 1 end)` — an `if` with no `else` branch has no value in the untaken case, and assignment itself never produces a value. This is deliberate, and rules out two common mistakes: confusing `=` (assignment) with `==` (comparison), and accidentally treating a control-flow construct as if it produced a value it might not have.

A bare expression is also allowed to stand alone as its own statement line, its value simply discarded — this is how you call a function purely for its side effect, e.g. `some_function(1, 2)` on its own line.

## Comments

`#` starts a comment: everything from `#` to the end of that line is ignored, whether it's the whole line or trails after a statement. There's no separate multi-line form — a block comment is just several consecutive `#` lines, the "zero, one, or infinity" design goal applied to comments themselves: repeating the one single-line form already gets you the "infinity" case for free, so a second, dedicated multi-line construct would only cover ground the first one already does.

```
# This whole line is a comment.
let health = 100   # so is this part, after the code
```

`#`, not `//`: `//` is already Zak's floor-division operator (see "Math operators" below), and a comment marker is lexer-level trivia, recognized independently of grammar position — the same two characters can't mean both a comment and an operator without making comment-recognition depend on surrounding context, which is exactly the kind of special-cased, position-sensitive rule the design goals above rule out. `#` isn't a departure from the actual porting target either: Squirrel's own reference manual documents `#` as an alternative to `//` for single-line comments (added there for Unix shebang-line compatibility), so it's already legal Dinky/Squirrel syntax, not a new convention introduced by Zak. (Lua, Zak's other reference language, uses `--` and has no `#` form — a `#`-based comment isn't a universal convention across every language Zak draws from, just the one that avoids the `//` conflict and happens to already be valid in the actual porting source.)

A `#` inside a string literal is ordinary text, not a comment — comments are only recognized between tokens, never while a string's own quote-delimited body is being read (see "Strings" below).

## Built-in types

### Strings

A string literal is double-quoted:

```
"Ray here, nice to meet you."
```

Zak used to also accept `'...'` as an equivalent, single-quoted form — dropped, checked directly against all four reference languages first, not assumed: Squirrel's `'a'` isn't a string at all, it's a *character* literal (`typeof('a') == "integer"`, and more than one character is a hard compile error there), so real Squirrel never had "two ways to write a string" to begin with; Python's and Lua's `'...'`/`"..."` are fully interchangeable, so nothing is lost matching them; Ruby's own split is a real behavioral distinction (double-quoted strings interpolate and process escapes, single-quoted ones do neither) that Zak's two forms never actually encoded — they were 100% equivalent already, just two spellings of the same thing. `'` is now an ordinary character, not a delimiter — an apostrophe inside a string needs no escaping (`"it's fine"`), the one practical need the second form used to serve.

Use a backslash to include a `"` that would otherwise end the string:

```
"Nice \"double quotes\" you have here"
```

And a backslash itself is escaped the same way:

```
"Uh-oh, look at that \\ inside a string!"
```

These map to Elm's `String` type.

### Numbers

Numbers are floating point:

```
1
1.0
0.99
-5
```

There is no separate integer type — everything numeric is a `Float`. Negative numbers use a unary `-` prefix operator (see "Math operators" below), not a sign baked into the literal, so it applies uniformly to any expression, not just number literals.

### Booleans

```
true
false
```

These map to Elm's `Bool` type.

### Nil

`nil` is a single literal value representing "no value." Unlike the other types, it has no natural "empty" counterpart to reach for — it exists specifically for cases where a value is genuinely optional and none of the other types' empty forms (`""`, `0`, `[]`, `{}`, `false`) fit. `==`/`/=` work on `nil` like any other value, so checking for it needs no special syntax:

```
if some_value == nil:
    ...
end
```

`nil` is never produced implicitly — there is no default value for anything. In particular, a `let` binding always requires an initializer; `let name` with nothing assigned is not valid. If you want something to start out empty, write `= nil` yourself.

### Arrays

An array is written as a comma-separated sequence of expressions in square brackets:

```
[1, 2, 3]
[]
```

Arrays are unrestricted, hence elements don't need to share a type:

```
[1, "hello", true, nil, { x = 1 }]
```

Like a table, an array is a **reference, not a plain value** — passing one to a function, or storing one in a `let`, never copies it. This matches Python's list model (`lst.append(x)` inside a function is visible to the caller), not a contrast with it: in Zak, arrays and tables both have identity (see "Tables" below); only strings, numbers, booleans, and `nil` behave like plain values with no identity of their own.

**Every `Array` function takes `array` first**, matching `Array.get(array, index)`'s own shape. This wasn't the original design — `array` used to come *last* in every function, by analogy with Elm's own `Array.append other array`-style signatures. That analogy turned out not to hold: Elm's own last-argument convention only pays off because Elm curries and has `|>` (`ary |> Array.append other` reads naturally *because* of that mechanism), neither of which Zak has, while both of Zak's actual reference languages put the target first — Lua's own `table.insert(t, pos, value)`/`string.gsub(s, pattern, repl)`, and Squirrel's dot-method-call style (`a.append(x)`, the receiver written before the dot), both verified directly rather than assumed. Moved to match that real precedent instead, once the mismatch was noticed.

Arrays can grow and shrink in place: `Array.push(array, value)` appends `value` to the end of `array`, mutating it directly — every other name or field referring to that same array sees the new length, the same way it sees a changed slot. `Array.append(array, other)` is `push` generalized from one element to many: it appends every element of `other` to `array`, in the same order, also mutating `array` directly and leaving `other` untouched — still a targeted edit (the tail grows by exactly `other`'s elements, nothing ambiguous about what's changing), not the pure combine `String.append`'s name might suggest; strings have no identity to mutate in the first place, arrays do, so the two `append`s diverge on purpose (verified against precedent, not assumed: Squirrel's own array analog, `extend`, mutates the same way, and doesn't even define `+` for arrays at all). Argument order agrees between the two now, though: `String.append(a, b)` reads left to right as `a ++ b`, and `Array.append(array, other)` reads the same way — `array`'s own elements first, `other`'s after — argument order *is* content order for both, with `array` also happening to be the one mutated, matching `push`'s own `(array, value)` shape. `Array.pop(array)` is the reverse of `push`: it removes `array`'s last element, mutating it directly, and hands back *the removed value* rather than the array itself — the one array operation whose return value isn't the array, matching how every other language's equivalent (JS, Python, Ruby, Lua, Squirrel) behaves too. Popping an empty array is an error, not `nil`, the same way dividing by zero or reading past the end already are — though this is still an open point (see the appendix), not a settled decision. A slot can also be changed without resizing: `Array.set(array, index, value)` mutates `array` directly at `index` (see "Array" in the built-in functions reference). Every index operation is bounds-checked (`0 <= index < length(array)` is an error otherwise, not `nil`), and must be a whole number — `2.0` is fine (Zak has only one `Number` type, so `2.0` and `2` are the same value), but `2.5` is an error, not a silent round or truncate to a neighboring slot.

An index can also be read and written with bracket syntax, `array[index]`, as sugar for `Array.get`/`Array.set` — the same bounds-checking, and the same always-mutates behavior for a write:

```
let a = [1, 2, 3]
a[0]        -- 1, same as Array.get(a, 0)
a[0] = 99   -- mutates a directly, same as Array.set(a, 0, 99)
```

`[index]` chains freely with itself and with dot access, in either order, the same way dot access alone already chained: `matrix[0][1] = 99`, `Taylor.items[0].name = key`. This is the one place the language uses bracket syntax rather than a built-in function for something — a deliberate, conscious exception to "prefer a built-in function over a new operator" (see "Design goals" above), on the grounds that indexed read/write is common enough, and `Array.get`/`Array.set` (or a future `Array.get(array, index)` spelled out at every position in a chain) are cumbersome enough by comparison, to be worth its own syntax; every other array operation still goes through `Array.*` functions, not new syntax.

This follows a general rule for collections, meant to apply to arrays and tables alike as the built-in library grows: **a targeted edit mutates in place; a whole-collection derivation returns a new value.** A targeted edit is one where the caller already knows exactly what's changing — a slot to overwrite (`Array.set`), a specific value being appended (`Array.push`) — so mutating in place is unsurprising and there's no reason to pay for a copy; this is the same always-mutates behavior as a table field assignment. `Array.map`/`Array.filter`/`Array.foldl`/`Array.foldr` are whole-collection derivations — a *different* value computed from this one via an arbitrary caller-supplied function — and those always return a new value regardless of whether the result happens to be the same length as the input, because "transform this into something else" and "edit the thing I'm holding" are different operations even when they'd produce a same-shaped result. This is also why none of these functions gets a mutating `!` twin (or, for `Array.set`/`Array.push`, a copy-returning one): for each operation, only one of the two behaviors is ever offered, decided by which category it's in, not a naming choice per function (see "Identifiers and reserved words" below for why this also matches real precedent, not just internal consistency). A constructor like `Array.range(lo, hi)` sits outside this rule entirely rather than being a third exception to it — there's no existing array to mutate or derive from in the first place, so the question of which behavior it gets doesn't arise. `Array.clone(array)` sits outside it too, the other direction: an existing array to copy from, but no caller-supplied function driving the copy the way a real derivation has — when an independent copy is actually needed, rather than the shared-by-reference behavior every other array operation gives by default, `Array.clone` is that copy, one level deep (see "Table" below for the same function on the table side).

### Tables

A table is a set of named fields, written as a comma-separated sequence of `name = expr` pairs in curly braces:

```
let Taylor = {
    name = "Taylor",
    health = 100,
    greet = function(self):
        return "Hi, I'm " ++ self.name
    end
}
```

Note that `{}` is an empty table.

A field is read and written with dot syntax, so reysing the `Taylor` table above we can write:

```
Taylor.health
Taylor.health = 99
Taylor.health = Taylor.health - 1
```

Tables are **mutable in place** — assigning to a field mutates the table itself rather than producing a new one, the same targeted-edit-mutates rule `Array.set`/`Array.push` already follow (see "Arrays" above). This is the JS-object/Lua-table model, not Elm's immutable-table-with-update-syntax model. Assigning to a field that doesn't exist yet creates it, rather than erroring — matching JS, Lua, Python, and Ruby's equivalent-of-table types, where "update" and "add a new field" are the same operation, not two different ones: `Taylor.new_field = "blah"` just works, whether or not `new_field` already existed. When an independent copy is actually needed instead of this default shared-by-reference behavior, `Table.clone(table)` gives one, one level deep — same `Array.clone` semantics described above, ported to fields instead of elements.

A function that receives a table (see "Functions" below) can mutate it directly through whatever name it was passed under.

Dot access chains, so a field can hold another table and be reached through it:

```
Taylor.a.b.c = 99
```

There is no auto-vivification of *intermediate* steps, though: every step of the chain except the last must already exist. `Taylor.a` and `Taylor.a.b` each have to already be tables before `c` can be read or set on the last one — a missing or wrong-typed intermediate step is an error, not something the assignment creates on the fly. Only the chain's *last* step gets the "creates it if missing" treatment described above; reaching through a chain of not-yet-existing tables isn't something a single assignment does for you.

A chain's own starting point doesn't have to be a bare name, either — anything that evaluates to a table works, including a function call: `Actor.current().health = 100` is valid, writing through whatever table `Actor.current()` returns. Checked directly rather than assumed: real Squirrel (`getTable().x = 99`) and Lua (whose own formal grammar explicitly allows a function call, or even a parenthesized expression, as an assignment's base — `prefixexp ::= var | functioncall | '(' exp ')'`) both already work this way, and Zak's own *read*-side grammar already let `.field`/`[index]`/`(args)` chain onto any expression — only the write side used to insist on a bare name. The one thing that's still rejected is a target with *no* chain at all when the base isn't a name — `walk_to(Taylor, 100, 200) = 1` is still a hard error, since there's no slot to rebind for a bare call's own result, only for whatever it returns.

### Functions

A function literal is written with its parameter list and a block:

```
function(a, b):
    return a + b
end
```

Functions are values like any other — a function literal is an expression, and can be passed around, stored in a table field (as `greet` is, above), or bound to a name:

```
let add = function(a, b):
    return a + b
end
```

A function is called with parentheses, regardless of how many arguments it takes:

```
add(1, 2)
some_function()
```

A trailing run of parameters can have a default value, making them optional to pass: `function(a, b=1): ... end`.

See "Functions in depth" near the end of this manual for return values, recursion, closures, and default parameter values.

## Names, bindings, and scope

`let` introduces a new name, bound to the value of an expression:

```
let health = 100
```

Writing to that name again *without* `let` reassigns it, rather than declaring a new one:

```
health = 99
```

Two rules follow from this:

- `let name = ...` written a second time for the same name, in the same scope, is an error — you can't redeclare a name that's already bound there.
- Assigning to a name with no matching `let` anywhere reachable is also an error.

Every block — an `if`/`else` branch, a `while` body, a function body, and the top-level script itself — introduces its own scope, chained to whatever scope encloses it. A `let` binding is visible from its declaration point to the end of the block it's declared in, and disappears once that block ends. A nested block can declare a `let` with the same name as one in an outer scope, shadowing it for as long as the inner block runs.

One consequence of this: a `let` written *inside* a `while` body is recreated fresh on every iteration. An accumulator that needs to persist across iterations has to be declared *before* the loop, and only updated (via bare `=`) inside it:

```
let count = 0
while some_condition:
    count = count + 1
end
```

Because functions are values that can be handed off and called far from where they were defined, a function literal captures the scope that was active where it was *written*, not the scope of wherever it's eventually called from — a lexical closure, the same model JavaScript, Python, and Lua all use.

A `let` binding is transient: it exists only for the current run of its enclosing block or function, and disappears afterward. Anything meant to persist across separate runs of a script has to live somewhere else — a table field, for instance — rather than in a `let`.

`const` introduces a new name exactly the same way `let` does — same syntax, same scoping, same shadowing, and it accepts any expression a `let` would (a literal, a table, a function, a computed value):

```
const max_health = 100
```

The one difference: writing to that name again with bare `=` is a hard error, rather than an ordinary reassignment.

```
max_health = 50  -- error: “max_health” is const and cannot be reassigned
```

Everything else about `let` above — block scoping, shadowing, closures capturing it, disappearing at the end of its block — applies to `const` unchanged; a name declared `const` inside a function is just as gone after that function returns as a `let` would be, unlike Squirrel's own `const`, which ignores scope entirely and leaks to the top level. The error only fires for rebinding the name itself — a `const`-bound table's or array's own contents can still be written to, since that's a field/index write, not a reassignment of the name:

```
const player = { hp = 100 }
player.hp = 90    -- fine: mutates the table player points at
player = { }      -- error: reassigns the name itself
```

### Identifiers and reserved words

A name (for a `let` binding, a function parameter, or anything else user-chosen) starts with a letter or underscore and continues with letters, digits, or underscores, optionally ending in a single `?` or `!`. It cannot be one of the reserved words: `let`, `if`, `else`, `end`, `while`, `for`, `in`, `break`, `continue`, `return`, `function`, `and`, `or`, `not`. These are the only names special-cased at the tokenizer level, since they're part of the grammar itself. The keyword boundary check treats a trailing `?`/`!` the same as a letter/digit/underscore: `function?` is an ordinary name in its own right, not a truncated match of the `function` keyword plus a stray `?` — true both where a name is *declared* and where it's *used* (e.g. called).

A trailing `?` or `!` carries a conventional meaning, the same way it does in Ruby or Scheme, but nothing about it is checked or enforced by the language — it's purely a naming convention between the author and the reader: `?` signals that the name is a predicate (a function returning `Bool`, e.g. `ready?`), and `!` signals that calling it mutates the value passed to it in place, as opposed to returning a new one — useful for a script's own functions when the same operation could plausibly be offered either way and the name alone wouldn't tell you which. The stdlib itself no longer uses the `?` convention (`Array.is_empty`, `Array.contains`, `Table.contains` — deliberately explicit names instead, chosen over a `?`-suffix), but the convention remains valid grammar for a script's own predicates to use if the author wants to. Zak's own built-in collection functions don't need a `!`: whether a given one mutates or returns a new value is decided by a fixed rule (targeted edit vs. whole-collection derivation, see "Arrays" above), not a per-function naming choice, so no built-in ever needs a `!` twin to disambiguate itself from a plain counterpart — this matches Ruby's own actual convention, not just an assumption about it: Ruby reserves `!` for a method that has a plain counterpart of the same name to contrast against (`sort`/`sort!`, `map`/`map!`, `select`/`select!`), while its inherently-mutating methods with no such counterpart (`push`, `pop`, `delete`, `delete_at`, `clear`, `concat`, `insert`) get no bang at all — the same way Zak's `Array.push`/`Array.set` don't. At most one such character is allowed, and only at the very end of the name — `ready?`, `sort!`, and `push` are all valid; `read?y`, `!push`, and `ready!?` are not. There's no collision to guard against here: `!` isn't used anywhere else in Zak's grammar (inequality is `/=`, not `!=`, and negation is the word `not` — see "Comparison operators" and "Logical operators" below), and `?` isn't used anywhere else either.

A **leading** `_` carries a conventional meaning too, the same way it does in Python, Ruby, or C: it signals a "semi-private" name, one the author considers internal to whatever table or scope it's declared in, not meant to be read or written from outside. Exactly like `?`/`!`, nothing about this is checked or enforced — Zak has no actual visibility/privacy mechanism (a table's fields are always reachable by dot access from anywhere a reference to that table reaches), so `_soundid` is purely a signal to a reader, not a guarantee. It applies uniformly wherever an identifier is allowed — a `let` binding, a function parameter, a table field — not as a special case for any one of them. A bare `_`, with nothing after it, is a valid identifier in its own right, the same as `a` or `A`; there's no pattern-matching "throwaway" binding in Zak for it to collide with, so it carries no meaning beyond whatever the author intends by it.

`true`, `false`, and `nil` are not reserved words — they're ordinary values, pre-bound to those names in the outermost scope before any script runs, the same way a built-in function name is. Since they're just bindings like any other, they follow the same scoping rules as everything else in "Names, bindings, and scope" above: a script's own `let true = ...` would shadow the built-in `true` for the rest of that scope, rather than being rejected outright.

Unlike an ordinary `let`-bound global, though, `true`/`false`/`nil` are bound as `const` in that outermost scope — a bare `true = ...` reaching all the way down to it (no matching `let`/`const` anywhere closer) is a `ConstReassigned` error, guarding against the classic typo of accidentally repointing what `true` means for the rest of the program, rather than silently succeeding. This only guards *reassignment*: shadowing via `let true = ...` in a nested scope, described just above, is completely unaffected — that creates a fresh binding in its own scope, never touching the outermost one at all, and still succeeds exactly as before.

It's not silent, though: a `let`/`const` that shadows a `const` from any outer scope — not just `true`/`false`/`nil` in the outermost one, any `const` at any nesting level — queues a `LogWarning` (the same mechanism `Debug.log_warning(message)` itself uses, so it shows up wherever a script's own logging does), without changing what the statement does. Shadowing an *ordinary* (non-`const`) outer `let` is unremarkable, everyday scoping and never warns — this is specifically about the one case most likely to be a typo or an accidental name collision rather than a deliberate choice.

For example, these are all valid identifiers:

```
Taylor
intro_scene
bank123
CityClock
_soundid
_
```

## Operators

### Logical operators

```
and     logical AND — true if both operands are true
or      logical OR — true if either operand is true
not     logical NOT — true if the operand is false
```

`and`/`or` short-circuit: the right operand is only evaluated if the left one didn't already decide the result (`false and expr` and `true or expr` never evaluate `expr` at all). This matters not just for performance but for correctness — a right operand with a side effect, or one that would otherwise fail (e.g. an undefined name), is safely skipped whenever the left operand already settles the answer.

For example:

```
if Taylor.have_key and Taylor.health > 0:
    ...
end
```

### Comparison operators

```
==  equal to
/=  not equal to
>   greater than
<   lower than
>=  equal or greater than
<=  equal or lower than
in  membership: a value in an array, a field name in a table
```

`==` and `/=` work across every value type. The ordering operators (`>`, `<`, `>=`, `<=`) are defined for `Number`s and `String`s — comparing two `String`s orders them lexicographically by Unicode code point, the same order Elm's own `String`/`compare` already gives every `String` value, reused directly rather than hand-written. Ordering a `Number` against a `String` is a hard `TypeError`, same as any other type mismatch — there's no coercion in either direction, matching how `++` already refuses to coerce a `Number` into a `String` for concatenation. `Bool` and `Nil` have no ordering at all, in either direction, even against a value of their own type (`true < false`, `nil < nil` are both errors) — `==`/`/=` are the only comparisons they support.

This split was checked against Python, Lua, and Squirrel rather than picked from habit: string ordering is the one case all three actually define, though not identically (Lua's is locale-dependent — the same script's `<` could disagree with itself across two machines with different locale settings, which is a bad property for a shipped game; Python's and Squirrel's are both deterministic, matching the code-point order Zak inherits from Elm here). `Bool`/`Nil` ordering, where a language allows it at all, turned out to be an accidental side effect of something else, not a deliberate feature: Python's `bool` orders only because it's secretly an `int` subclass, and Squirrel's `Bool`/`Nil` "support" comes from an internal pointer-comparison fallback and a null-sorts-first rule neither of which reads as an intentionally designed comparison — Lua, by contrast, just errors on both, the same choice Zak makes here.

Equality is deliberately spelled `==`, distinct from the `=` used in assignment, so the two can never be confused for one another. 

Inequality is `/=` (Elm's spelling), rather than `!=`, to avoid mixing a symbol-shaped operator in among the word-based logical operators above.

Tables compare by identity, not by contents: two separately-created tables with identical fields are *not* `==` to one another — only a table compared against itself (reached through two different names, say) is. This follows from tables being mutable objects rather than values (see "Tables" above) — "are these the same object" is the meaningful question for those, the same way `===` works on objects in JS. Two function values are never `==` to one another either, not even a function compared to itself — Zak doesn't give functions a comparable identity the way tables have one.

`in` is sugar for `Array.contains`/`Table.contains`, matching whichever container the right-hand side actually is — `value in array` tests element *contents*, `name in table` tests a field *name*'s presence (own-keys-only). Checked directly against the reference languages before settling this, not assumed: real Squirrel's own `in` on an array is actually **index**-based, not value-based (`1 in [10, 20, 30]` is `true` there — 1 is a valid index — while `10 in [10, 20, 30]` is `false`, even though 10 is the first element's *value*) — Squirrel's `in` is fundamentally "does this key/slot exist," uniform across both container types, not Python's polymorphic "values for a list, keys for a dict." Zak's own `in` deliberately follows Python's version instead (matching `Array.contains`, which already tests values, not indices) — a conscious divergence from Squirrel specifically, not an oversight. Squirrel's `in` also never errors on a non-container right-hand side (silently `false` there, confirmed directly); Zak's is a hard `TypeError` instead, matching every other operator/native's own refusal to silently tolerate the wrong type. There's no fused `!in`/`not in` token (Squirrel has none either — `!(x in t)` is how it's actually written there) — Zak's own general-purpose prefix `not` already composes with `in` the same way it composes with any other expression, e.g. `not (x in array)`.

For example:

```
if Taylor.food == 0:
    ...
end

if Taylor.health /= 100:
    ...
end

if Taylor.name < "M":
    ...
end

if "sword" in inventory:
    ...
end
```

### Math operators

```
+   addition, e.g. a + b
-   subtraction, e.g. a - b
*   multiplication, e.g. a * b
/   division, always returns a float quotient, e.g. a / b
//  floor division — division rounded down, e.g. a // b
++  string concatenation, e.g. "a" ++ "b" is "ab"
```

Negative numbers use unary `-`, e.g. `-5`, `-some_value`, `-(a + b)` — a prefix operator that applies to any expression, not a sign folded into number literals. This is what lets `walk_to(Player, -50, 200)` stay unambiguous regardless of spacing, unlike languages (Elm among them) where a negative literal argument to a function call needs its own parentheses.

Dividing by zero (with `/` or `//`) is a runtime error, not a silent `Infinity`/`NaN` — among other things, this keeps `==` predictable, since `NaN` famously isn't even equal to itself under IEEE 754.

## Control flow

### Blocks

A block is a sequence of statements, each on its own line — there is no semicolon. Indentation is purely cosmetic; a block's actual boundaries are the keywords that open and close it (`:` to open, `end` to close), not whitespace.

A block can be empty, e.g. `if some_condition: end` with nothing between `:` and `end` is valid.

### Newlines inside brackets

A newline is the significant statement separator *between* statements, but not inside an unclosed `(`, `[`, or `{` — there, it's just more insignificant whitespace, since there's no ambiguity about what's being parsed (still mid-expression, until the matching close). This lets an array/table literal, a call's arguments, or a function's parameters span multiple lines:

```
let taylor = define_actor("Taylor", {
    health = 100,
    talk_to = function(self):
        return self.health
    end
})
```

Found missing (not just an unwritten rule — the parser genuinely rejected this) while porting `design/Bank.dinky` to `design/Bank.zak`: every multi-field object/room definition in that file assumes exactly this style, and none of it parsed until this was added. Scoped narrowly to brackets specifically — it doesn't change what a newline means anywhere else, so `if`/`while`/function bodies (which use `:`/`end`, not brackets) are unaffected.

### if

```
if some_condition:
    ...
else:
    ...
end
```

`some_condition` is an expression that must evaluate to a `Bool`. If it evaluates to `true`, the first block runs; otherwise, the `else:` block runs instead.

The `else:` branch is optional:

```
if some_condition:
    ...
end
```

Any number of `else if` branches can chain before the final, still-optional `else:`:

```
if a:
    ...
else if b:
    ...
else if c:
    ...
else:
    ...
end
```

Exactly one `end`, however many branches came before it — an `else if` isn't a separate grammar rule, it's `else:` whose own block happens to be a single nested `if`. `if a: ... else if b: ... end` and `if a: ... else: if b: ... end end` parse to the exact same tree; `else if` just saves writing (and indenting) the nested `if`/`end` pair yourself. Only the *first* matching condition's block runs, top to bottom, same as any other else-if ladder — falling off the end with no branch matched and no final `else:` runs nothing, same as a plain `if` with a false condition and no `else`.

### while

```
while some_condition:
    ...
end
```

The body runs repeatedly for as long as the condition evaluates to `true`; once it's `false`, execution continues after the loop.

### for

```
for element in some_array:
    ...
end
```

Runs the body once for each element of `some_array`, in order, binding `element` fresh to the current one on every pass — a *new* binding each time, the same way a `let` inside a `while` body is recreated fresh on every iteration, not one binding mutated in place. `element` only exists inside the loop body; it's gone once the loop ends, the same as any other block-scoped name. `some_array` is evaluated once, up front, to fix which array is being iterated — not re-evaluated on every pass.

No `let` in front of `element`, unlike an earlier version of this grammar. `let` earns its keep elsewhere by disambiguating two forms that share the same `name = expr` shape — `let x = ...` (a new binding) versus bare `x = ...` (reassigning an existing one). `for`'s loop variable was never actually in that situation: there's no second, "reuse an existing name" form of `for` for a keyword to disambiguate against, the same reason a function's own parameters (`function(a, b): ... end`) never needed `let` either — a fresh per-call binding with no competing form to confuse it with isn't the thing `let` exists to mark. This was originally motivated by JavaScript's `for...of`, which really does need a keyword — but only because it has *two* forms (`for (const x of arr)`, fresh, versus `for (x of arr)`, reused and reassigned each pass) where forgetting the keyword silently switches which one you get. Zak's `for` never had that second form to begin with, so the footgun the keyword was guarding against doesn't exist here — and "zero, one, or infinity" already picked exactly one behavior for `for`, independent of whatever keyword marks it. Lua's `for i, v in ipairs(t) do` and Squirrel's `foreach (i, v in arr)` confirm the same call externally: neither needs a declaration keyword for their loop variables either.

Iteration is **live**: each pass reads the array's *current* contents, so a mutation from inside the body (`Array.push`, `Array.set`) can be seen by later passes — pushing during the loop means the loop will reach the newly-added element too, before it ends. This matches the overwhelming precedent among languages Zak already draws from: Squirrel's `foreach`, Ruby's `Array#each` (whose own docs describe this as an explicit, supported feature, not just a side effect), and Python's own `for` all iterate live; Lua's table traversal (`next`/`pairs`) allows modifying or clearing existing entries mid-traversal too, while specifically disallowing adding brand new ones. Snapshotting at loop start (immune to this) was considered and deliberately not chosen, on exactly that "follow widely-used-language convention" ground — though it's a call worth revisiting if it ever causes real trouble, not a permanent one.

Only an `Array` can be iterated this way — a `Table` doesn't have a `for`-compatible form (see "Tables" above): unlike an array, there's no single unambiguous answer to what iterating a table's fields would even mean (values? keys? pairs?), and no defined order to do it in either.

### break / continue

```
while some_condition:
    if some_other_condition:
        break
    end
    ...
end
```

`break` exits the nearest enclosing loop immediately; execution continues right after that loop, the same place it would have ended up once the condition next turned `false` (or, for `for`, once the array ran out of elements). `continue` skips the rest of the current pass through the loop body and goes straight back to the next iteration — re-checking the condition for `while`, or advancing to the next element for `for` — from there.

"Nearest enclosing" matters for nested loops: `break`/`continue` only ever affect the loop (`while` or `for`) they're lexically written inside, never one further out.

`break`/`continue` are only valid somewhere lexically inside a `while`/`for` body — this is checked when the script is parsed, not when it runs, since it's a purely structural fact about where the keyword appears in the source, not something that depends on a value only known at runtime. A `function(...):...end` literal resets this, even when the literal itself is written inside a loop: a `break`/`continue` in a function's body only counts if there's a loop *inside that same function body* enclosing it — the same way `return` doesn't leak control back into whatever loop happens to be running wherever the function eventually gets *called* from. This matches how Python and JavaScript treat `break`/`continue` inside a nested function.

## Runtime errors

Every runtime error (`TypeError`, `UndefinedName`, `IndexOutOfBounds`, ...) carries the source position — row and column — of the statement that raised it, alongside whatever the error itself already tableed (an operand's value, a name, an expected/got pair). This is *statement-level*, not per-expression: the position tags the whole statement a failing sub-expression lives inside, not the sub-expression itself. `1 + (2 / 0)` inside a `let x = ...` reports where the `let` is, not where the `/` is. A statement is small enough in practice — one line, almost always — that this loses little precision while keeping every existing error-raising call site untouched.

Nesting reports the innermost statement, not an outer one: a failing `return` inside an `if` body is tagged with the `return`'s own position, not the `if`'s. Position tagging only ever happens once per error — the first (innermost) statement boundary an error crosses on its way back out claims it, and every statement boundary further out leaves an already-tagged error alone.

A bare expression evaluated on its own (outside any statement — the way the in-browser ZakRunner tool's expression mode works) has no enclosing statement to tag, so its errors carry no position.

## Operator precedence

Operators bind according to the following table, from loosest (evaluated last) to tightest (evaluated first):

| Precedence (low → high) | Operators | Associativity |
|---|---|---|
| 1 (loosest) | `or` | left |
| 2 | `and` | left |
| 3 | `not` (unary) | — |
| 4 | `==` `/=` `>` `<` `>=` `<=` `in` | **non-associative** |
| 5 | `+` `-` `++` (binary) | left |
| 6 | `*` `/` `//` | left |
| 7 (tightest) | unary `-` (negation) | — |

Comparisons are **non-associative** rather than chaining — `a == b == c` is a parse error, not shorthand for `a == b and b == c`. This avoids any ambiguity over whether chaining means "AND the comparisons together" or "compare left to right against the previous result."

Parenthesized grouping `(expr)` overrides precedence anywhere in an expression, e.g. `-(a + b)`.

For example, `a + b == c and d or not e` parses as `(((a + b) == c) and d) or (not e)`.

## Functions in depth

A function body can exit early and produce a value with `return`:

```
let abs = function(n):
    if n < 0:
        return -n
    end
    return n
end
```

`return` can appear anywhere inside a function body, including nested inside `if`/`while` — it doesn't have to be the last line. A bare `return`, with no expression, is shorthand for `return nil`. If a function body finishes running without ever hitting a `return`, calling it evaluates to `nil`.

A function bound with `let` can call itself by name, so direct recursion works without anything special:

```
let factorial = function(n):
    if n == 0:
        return 1
    end
    return n * factorial(n - 1)
end
```

Because a function literal is a closure over the scope where it was written, a function can be built to remember state between calls, for instance a counter that increments itself each time it's called:

```
let make_counter = function():
    let count = 0
    return function():
        count = count + 1
        return count
    end
end

let next = make_counter()
next()
next()
```

Here, the inner function returned by `make_counter` keeps its own private `count`, captured from the scope of the call that created it — each call to `make_counter()` produces an independent counter.

A trailing run of parameters can be given a default value, making them optional to pass:

```
let greet = function(name, greeting="Hello"):
    return greeting ++ ", " ++ name ++ "!"
end

greet("Taylor")                 -- "Hello, Taylor!"
greet("Taylor", "Hi")            -- "Hi, Taylor!"
```

Calling always fills parameters positionally, left to right — there is no way to name an argument (`greet("Taylor", greeting="Hi")` is not valid syntax), matching Squirrel's own model exactly rather than Python's. Once a parameter has a default, every parameter after it must too: `function(a=1, b): ... end` is a syntax error, not something caught later at call time.

A default is evaluated fresh on every call that actually needs it — never at the point the `function(...)` literal itself is written, and never at all for a call that supplies every argument. This matters for a default that's an array or table literal:

```
let add_to_list = function(item, list=[]):
    Array.push(list, item)
    return list
end

add_to_list(1)    -- [1]
add_to_list(2)    -- [2], not [1, 2]
```

Each call that omits `list` gets its own independent empty array — not one array shared and mutated across every call that skips it. This is a deliberate departure from Squirrel's own actual behavior: Squirrel evaluates a default exactly once, when the function is defined, and reuses that single value forever after — confirmed directly by running it, not assumed — which means a Squirrel `list=[]` default *is* shared and grows across every call that relies on it, the same well-known "mutable default argument" gotcha Python has for the same reason. Zak evaluates the default itself, not just the check for whether one is needed, at call time instead, specifically to avoid inheriting that bug.

A default is evaluated in the function's own enclosing scope, the same scope its body closes over — never a partially-built call frame, so a default cannot reference an earlier parameter:

```
let bad = function(a, b=a):    -- error: `a` is not defined
    return b
end
```

`a` isn't in scope yet at the point `b`'s default runs; only outer, already-defined names (ordinary closure capture, same as anywhere else in a function body) are reachable from a default expression.

## Appendix: Formal grammar (EBNF)

This is the formal grammar for everything settled above. Notation: `::=` defines a rule, `|` separates alternatives, `[ x ]` means `x` is optional, `{ x }` means zero or more repetitions of `x`, and literal tokens are quoted.

This is a first pass — a few of the choices below are transcription decisions this grammar needed in order to be unambiguous, but weren't explicitly pinned down in the prose above (called out after the grammar).

### Lexical grammar

```
digit        ::= "0" | "1" | ... | "9"
letter       ::= "a" | ... | "z" | "A" | ... | "Z"
identifier   ::= ( letter | "_" ) { letter | digit | "_" } [ "?" | "!" ]

number       ::= digit { digit } [ "." digit { digit } ]

string       ::= '"' { string-char-dq } '"'
               | "'" { string-char-sq } "'"
string-char-dq ::= any character except '"' or "\", or "\" followed by any character
string-char-sq ::= any character except "'" or "\", or "\" followed by any character

reserved-word ::= "let" | "if" | "else" | "end" | "while" | "for" | "in"
                | "break" | "continue" | "return" | "and" | "or" | "not" | "function"

comment      ::= "#" { any character except newline }
```

An `identifier` token that matches a `reserved-word` is not a valid identifier — these are the only names special-cased at the tokenizer level, since they're part of the grammar itself.

`true`, `false`, and `nil` are *not* reserved words — they tokenize as ordinary `identifier`s, pre-bound to those values in the outermost scope (see "Identifiers and reserved words" above). The same goes for built-in function names. A script can shadow any of them with its own `let`, following the ordinary scoping rules.

Statements within a block are separated by a newline, which is a significant token here (unlike other whitespace, which is not). Indentation carries no grammatical meaning. A `comment` is insignificant, ordinary whitespace at the tokenizer level, skippable wherever whitespace already is — including immediately before the newline that separates two statements — but, like every other kind of whitespace, it is never itself *part of* that separator: a `comment` always stops before the newline, which still has to be there for its own sake.

### Syntactic grammar

```
program    ::= block

block      ::= { statement }

statement  ::= let-stmt
             | assign-stmt
             | if-stmt
             | while-stmt
             | for-stmt
             | break-stmt
             | continue-stmt
             | return-stmt
             | expr-stmt

let-stmt    ::= "let" identifier "=" expression
assign-stmt ::= assign-target "=" expression
assign-target ::= identifier
                | expression path-segment { path-segment }
path-segment  ::= "." identifier | "[" expression "]"

if-stmt    ::= "if" expression ":" block else-branch "end"
else-branch ::= "else" "if" expression ":" block else-branch
              | "else" ":" block
              | (* nothing *)
while-stmt ::= "while" expression ":" block "end"
for-stmt   ::= "for" identifier "in" expression ":" block "end"
break-stmt ::= "break"
continue-stmt ::= "continue"
return-stmt ::= "return" [ expression ]
expr-stmt  ::= expression
```

`break-stmt`/`continue-stmt` carry one restriction this grammar can't express context-free: each is only valid where a `while`/`for` body lexically encloses it, resetting at the boundary of a `function-literal`'s own block (a `break`/`continue` inside a nested function body only counts against a loop *inside that same function body*, never one enclosing the function literal itself — the same boundary `return` already respects, just in the opposite direction). This is checked during parsing, not deferred to the interpreter, since it's a fact about the source's structure, not about any runtime value.

Expression grammar follows the precedence table directly — each rule below binds tighter than the one above it:

```
expression        ::= or-expr

or-expr           ::= and-expr { "or" and-expr }
and-expr          ::= not-expr { "and" not-expr }
not-expr          ::= "not" not-expr | comparison-expr

comparison-expr   ::= additive-expr [ comparison-op additive-expr ]
comparison-op     ::= "==" | "/=" | ">" | "<" | ">=" | "<=" | "in"

additive-expr     ::= multiplicative-expr { ( "+" | "-" | "++" ) multiplicative-expr }
multiplicative-expr ::= unary-expr { ( "*" | "/" | "//" ) unary-expr }
unary-expr        ::= "-" unary-expr | postfix-expr

postfix-expr      ::= primary-expr { ( "." identifier ) | ( "[" expression "]" ) | ( "(" [ arguments ] ")" ) }
arguments         ::= expression { "," expression }

primary-expr      ::= string
                    | number
                    | identifier
                    | array-literal
                    | table-literal
                    | function-literal
                    | "(" expression ")"

array-literal     ::= "[" [ expression { "," expression } ] "]"

table-literal     ::= "{" [ table-field { "," table-field } ] "}"
table-field       ::= identifier "=" expression

function-literal  ::= "function" "(" [ parameters ] ")" ":" block "end"
parameters        ::= parameter { "," parameter }
parameter         ::= identifier [ "=" expression ]
```

`comparison-expr` encodes non-associativity directly: at most one comparison operator is allowed per expression, so `a == b == c` has no valid parse.

`parameters` carries a restriction this grammar can't express context-free either, the same way `break-stmt`/`continue-stmt` do above: once a `parameter` has a default, every `parameter` after it must too — `function(a=1, b)` has no valid parse. Checked during parsing (`Zak.Parser`'s `validateTrailingDefaults`), not deferred to the interpreter, for the same reason as `break`/`continue`'s own restriction: it's a fact about the source's structure, not about any runtime value.

### Open points this transcription surfaces

* ~~**Trailing commas.** `table-literal` allows an optional trailing comma after the last field (matching the style already used in examples, e.g. `look_at = function(self): ... end,`); `array-literal`, `arguments`, and `parameters` don't yet allow one. Worth deciding whether all four should agree.~~ **Resolved:** the other way — dropped everywhere, not extended everywhere. `table-literal`/`array-literal`/`arguments`/`parameters` now share one `commaSeparated` parser helper (`Zak.Parser`) that requires an item after every comma, no exceptions; a trailing comma anywhere (`[1, 2,]`, `{ x = 1, }`, `f(1, 2,)`, `function(a, b,): ... end`) is a syntax error. Not worth having in only one position for consistency's sake, and not worth the added grammar/parser surface to have everywhere either.
* ~~**Comments** have no lexical rule yet — still an open item from earlier.~~ **Resolved:** see the "Comments" section near the top of this document and the `comment` rule in the lexical grammar above — `#` to end of line, no separate multi-line form.
* ~~Open point, not yet decided: a `const` binding form, as a read-only complement to `let`. Among other things, this could eventually be used to protect `true`/`false`/`nil`/built-ins from accidental shadowing, if that turns out to matter in practice.~~ **Resolved:** see "Names, bindings, and scope" above — `const name = expr`, scoped and shadowed exactly like `let`, accepting any expression. The only real design question was which reference language's `const` to follow, and the two obvious candidates disagreed with each other on both axes, confirmed by actually running each rather than assumed: Squirrel's own `const` (Zak's primary porting reference) is a compile-time, scope-ignoring symbol restricted to scalar literals — declared inside a function, it's still visible at the top level afterward, and a table/array/computed-expression value is a hard compile error there. Zak's `const` deliberately doesn't carry over either restriction, following JS's model instead (block-scoped like any other binding, any value) — copying Squirrel's own scope-leaking behavior would have made `const` behave differently from `let` in Zak's own scoping model, which reads as more surprising *inside* Zak than diverging from the reference does.
* Open point, not yet decided: now that arrays have identity like tables (see "Arrays" above), does `==` compare them by identity (matching tables) or by contents (matching Python's list `==`)? Not addressed in "Comparison operators" above.
* Open point, not yet settled: `Array.pop` on an empty array currently raises a hard error (`EmptyArray`), matching Squirrel's own `pop` (verified against its source, which throws rather than returning null) and Zak's existing preference for a hard error over a silently-forgiving result on a degenerate input (division by zero, an out-of-bounds index, a non-integer index all work this way already). But returning `nil` instead — closer to JS/Ruby's own convention for their equivalent — is still on the table, especially for a "drain a queue until empty" idiom where checking length before every pop, or catching a hard error, is more ceremony than a plain `if popped == nil:` check would be. Not decided either way yet.
* Open point, not yet decided: should `if`/`while`/`and`/`or`/`not` accept *any* value (Python/Lua/Squirrel-style truthy/falsy), not just a real `Bool`? Raised against the "Third validation pass" section's ternary finding below — a truthy check would let `cond and a or b` stand in for a ternary with no new operator at all, which is exactly the kind of "prefer an existing construct over new syntax" outcome this manual's own design goals ask for. Two real reasons this isn't a clear win, though, not just a style preference:
  - **The `cond and a or b` idiom has a well-known footgun in every language that supports it, not a hypothetical one.** It silently gives the wrong answer whenever `a` itself is falsy: `cond and false or "default"` returns `"default"` even when `cond` is true, because `and`'s own result (`false`) is what `or` then falls through on — indistinguishable, from `or`'s perspective, from `cond` having been false to begin with. This is exactly why Python added a *real* ternary (`a if cond else b`) rather than leaning on its own `and`/`or` short-circuiting the way Zak's proposal would — precedent here argues both ways at once (the idiom is real and widely used, *and* the language that popularized it eventually grew a dedicated alternative specifically because of this gotcha).
  - **Reference languages don't even agree on what "falsy" means, as far as memory serves — worth re-checking against each one's real manual/source before deciding, not just this bullet's own say-so.** Lua's own documented rule is that only `nil` and `false` are falsy — `0` and `""` are both truthy. Python's (and JS's) is wider: `0`, `""`, and empty collections are *also* falsy, alongside `None`/`nil`/`false`. Squirrel — Zak's actual porting target, and so the one that matters most here — is remembered as following the C-derived "any nonzero number is true" rule (`smell_count && isWaterSource` in `design/MainStreet.dinky`'s own `VERB_OK(smell)`, "Third validation pass" section, only reads as a sensible truthiness check under that rule), but this hasn't actually been re-confirmed against Squirrel's own manual/source in this pass, the way this document's other Squirrel claims elsewhere have been — flagged as recalled, not verified, so a real decision here checks it first rather than inheriting an unconfirmed assumption. Picking one isn't just "match the reference," either — Zak already draws from more than one reference language, and they disagree with each other on exactly this point.
  
  Not decided either way — flagged so a future decision starts from these two concerns instead of re-discovering them.
* ~~The `for let id in collection:...` works but it reads wrong to me. The "for let..." is awkward to read. Think a bit more about this.~~ **Resolved:** `let` never actually disambiguated anything here (see "for" above) — a function's own parameters bind fresh names with no `let` either, for the same reason. Dropped: `for element in collection: ... end`, matching Lua's/Squirrel's own loop-variable syntax, neither of which needs a declaration keyword.
* Open point, not yet decided: destructuring sugar on `let` — `let one, two = foo()` (or `let [one, two] = foo()`) unpacking `foo`'s return in one statement instead of two `Array.get` calls. Checked against real multi-return precedent first, and it's thinner than it looks: Squirrel has neither multi-return nor destructuring at all (`return 1, 2` is just its C-style comma operator discarding the `1`; `local a, b = foo()` declares two locals where only `b` gets initialized — confirmed by actually running it, not just reading about it); Python has no real multi-return either, just one tuple plus *generic* sequence-unpacking assignment (the same mechanism as `a, b = [1, 2]`), which is naturally arity-strict (`ValueError` on a length mismatch) precisely because it isn't a special calling convention; Lua is the only one with a genuine multi-value calling convention, and it's inherently arity-*forgiving* (confirmed by running it: extra returned values are silently dropped, missing ones silently padded with `nil`) — the opposite of every arity/bounds decision Zak has made so far (`WrongArgCount`, `IndexOutOfBounds`, `NotAnInteger`, `EmptyArray` are all hard errors, never a forgiving default). A real multi-value calling convention (Lua's route) would also ripple through the interpreter far beyond `let`: `Signal`'s `Returning Value` and `callFunction`'s `Result RuntimeError ( Value, State )` both return exactly one `Value` today, a shape shared by every native function in the file. The more promising route, if this is ever picked up: skip a new calling convention entirely — a function already can return "multiple values" today via an ordinary array (`return [1, 2]`) or table (`return { sum = a, count = b }`, likely the better fit once there's more than a positional pair) — and add destructuring only as `let`-level sugar over the array Zak already has, expanding to the equivalent `Array.get` calls with a hard length check. That keeps `return`/`Signal`/`callFunction`/every native's signature untouched, and lands arity-strict for free, matching Python's route rather than Lua's.
* Open point, not yet decided: Delores's Boot.dinky  has a function main() {...} It would be good to have a way to designate an extry point for a Zak program, altought with the current setup (Add One.zak, Two.zak, then Boot.zak, etc.) it isn't clear how to make it work: how does the interpreter know where to start looking for a main() function? Boot.dinky import other Dinky files as a plain include, but we don't have this option since we need to do a HTTP fetch. One possibilty is to run a simple Zak "bundler", which looks for all the files in a given directory, concatenate them all and create a Boot.zak with them. But how to specify an order for the imports?
* ~~Open point, not yet decided: `Table.each(table, function(key, value): ... end)` / `Array.each(array, function(value): ... end)` — a callback-based iteration primitive, replacing the earlier `Table.keys`-returns-an-`Array` idea (dropped: an extra built-in plus a second `for`-loop just to consume it, when a single call already does the whole job).~~ **Resolved:** shipped as `Array.each`/`Table.each`, both in `builtinNatives` — see `design/Zak Built-in Functions.md`'s "Array"/"Table" sections. Borrowed from Gleam's `list.each` ("calls a function for each element in a list, discarding the return value") and matching Ruby's own `each` as the idiomatic entry point for both `Array`/`Hash` iteration there — real precedent for a single callback-shaped primitive covering both container kinds, not just Zak's own `map`/`filter`/`foldl`/`foldr` already being that shape. `Table.each` sidesteps a `for key, value in table: ... end` grammar extension entirely (no two-loop-variable syntax needed — an ordinary function's parameter list already takes two), and the values/keys/pairs ambiguity "Arrays" above flags for `for`-over-table doesn't apply either, since `each` always hands over both. Also directly covers the actor-defaults copy-merge factory the (superseded) delegation open point below was aimed at: `Table.each(actor, function(key, value): Table.set(instance, key, value) end)` overlays one table's fields onto another, no delegation needed — see that point for the full reasoning. Both return `nil` and are a no-op on an empty `array`/`table`.
* Open point, not yet decided: `Table.each`'s field iteration order. `Zak.Runtime`'s `Heap` (`Dict Int (Dict String Value)`) is an Elm `Dict`, iterated key-sorted, never insertion order — verified this is *not* free real-world behavior either (Squirrel's `foreach`/Lua's `pairs()` are hash-bucket order, independent of insertion sequence, confirmed directly; Python/Ruby both guarantee real insertion order). Shipped `Table.each` uses `Dict.toList`'s natural order for now, a deliberate choice to keep that pass small (see its own doc comment in `Zak.Interpreter`) — the live design for fixing it still leans toward a separate `State.tableOrder : Dict Int (List String)` side-field (mirroring `arrayHeap`'s own precedent, not a `Heap` value-type change) rather than plain `Dict.toList` order, to avoid a surprising-relative-to-Python/Ruby default. Not started.
* Open point, not yet decided: whether `Array`'s existing `for x in array: end` statement should stay, be deprecated in favor of `Array.each`, or both stay ("I'm not sure anymore I want to keep that `for .. in` statement"). The one concrete difference found so far: `break`/`continue` are lexically scoped to the function body they're written in (confirmed directly via `Signal`/`callFunction` in `Zak.Interpreter` — a `Signal` never crosses a function-call boundary), so they can stop a `for`-loop but can never reach out of an `Array.each` callback to stop the caller's iteration — the same limitation `Array.map`/`filter`/`foldl`/`foldr` already have, and Gleam's own `each` has too, not a new one `each` introduces. Nothing in the ported content actually uses `break`/`continue` inside a `for` today (checked directly, no real hits), so this isn't blocking anything yet — but dropping `for..in` would give up Zak's only early-exit-capable loop, a real capability, not just a style choice. Not started.
* ~~Open point, not yet decided: Squirrel-style table delegation (`t.setdelegate(proto)`), the *only* OOP mechanism Dinky itself actually uses ("No `class` keyword. OOP is table literals + `setdelegate(obj, proto)` prototype chaining", `design/Dinky Grammar.md`'s own notes) — needed to port any real Dinky content that relies on it.~~ **Superseded:** the actual real-world need this was aimed at — `ActorHelpers.dinky`'s `base_actor`/`_defineActor`, a single shared defaults table every actor instance pulls from — doesn't actually need *live*, per-read delegation at all, since `base_actor` there is built once and never mutated afterward; a one-time copy-merge factory at construction time behaves identically in every case actually observed, needs no new interpreter machinery (no `RuntimeError`, no `State` field, no change to `getTableField`'s lookup path), and only depends on `Table.each` — now shipped, see the point above, for the merge pattern and the full tradeoff against delegation. The design/investigation work below is kept, not deleted, since it's still the accurate record of what real Squirrel delegation does and why a full port was rejected in favor of the simpler approach — just no longer the planned path:
  - Squirrel's actual behavior, confirmed directly: `t.setdelegate(proto)`/`t.getdelegate()` set/read a single delegate slot (replacing any previous one, `null` removes it); a **field/method read** (`t.field`, `t.method()`) falls through the delegate chain (verified multi-level) when missing on `t` itself; `in`/`foreach` only ever see a table's own keys, never a delegate's (`rawget`/`rawset`/`rawin` bypass delegation the same way, by design); `setdelegate` itself rejects both a direct self-delegate and an indirect cycle outright ("delegate cycle"), rather than looping later at lookup time; the delegate argument must be a table or `null`, anything else is a hard type error. Squirrel's `this` inside a delegated method binds to the original receiver, not whichever table the method was actually found on — confirmed directly, and the one piece of real "magic" in the whole mechanism.
  - Squirrel's plain `=` is *not* simply local, either: verified directly that `t.field = x` writes **through** to a delegate's existing slot when `field` isn't on `t` itself, and errors outright if the key isn't found anywhere in the chain at all — `<-` (newslot) is the actual "always create locally" operator, a separate token from `=`.
  - The settled design deliberately does **not** port that `=`/`<-` split, or `this`-binding: Zak's `.field = value` is already unconditional-create-on-the-target (`design/Zak Language Implementation.md`'s own "Tables" section, already shipped, independently justified, matching JS/Lua/Python/Ruby) — porting Squirrel's write-through-the-chain `=` would mean either breaking that already-settled rule or adding a second assignment operator purely to keep it, for a behavior nothing prompting this actually needs (the common delegation idiom — shared methods/defaults on a proto, per-instance state on the instance — wants instance writes local anyway). And Zak has no implicit method dispatch at all to begin with — every existing table-method example (`design/Zak Language Implementation.md`'s own `greet = function(self): ...`) already takes `self` as an ordinary explicit parameter, so `t.method(t)` — a function value found by walking the delegate chain, called with `t` passed explicitly — already reproduces everything Squirrel's implicit `this` does, with zero interpreter changes to how calls work.
  - So the actual surface is narrow: two new built-ins, `Table.set_delegate(table, delegate)` / `Table.get_delegate(table)` (`table` first, matching every other `Table` function's own argument order; naming matches Zak's own `get_default`/`contains` convention, not Squirrel's unspaced `setdelegate`), living in `builtinNatives`'s existing `Table` entry; a new `State.tableDelegates : Dict Int Int` side-field (table heap id → delegate table heap id — same "narrow `Dict Int ...` side-field, not a `Heap` value-type change" pattern already used for `constNames` and proposed for `tableOrder` above); `getTableField` (which already backs `.field` reads, `Table.get`, *and* every intermediate step of a multi-segment assignment path like `Taylor.a.b.c = 99`) grows a delegate-chain fallback on miss, so all three inherit it from one change; `setTableField` stays untouched (writes always local, per above); `Table.get_default` gets rebuilt on top of `getTableField` so it inherits the same chain-following (currently its own direct, non-delegating lookup); `Table.contains` stays own-keys-only, unchanged, matching Squirrel's own verified `in` asymmetry deliberately. A new `DelegateCycle` `RuntimeError`, checked at `set_delegate` time by walking the candidate delegate's own chain, ports Squirrel's cycle rejection directly. Not started — no code, tests, or `RuntimeError`/`State` changes made yet, this bullet exists purely to record the settled shape of a future pass.
  - Checked against real usage, not just Squirrel semantics in isolation: read `ActorHelpers.dinky` (DeloresDev's own `base_actor`/`_defineActor`, the file `Engine Implementation.md`'s quoted `_defineActor` snippet comes from). It confirms the settled design above covers everything it needs — `"min_use_dist" !in actor`/`"cantReach" !in actor` are genuinely own-keys-only, matching `Table.contains` staying that way deliberately; `hideLayers()` calling `this.hideDefaultLayers()` (both methods live on `base_actor`, reached via delegation, then calling *each other*) is exactly the "explicit `self` threaded through nested calls" case the `this`-binding writeup above argues works with zero interpreter changes, as long as the port writes `self.hideDefaultLayers(self)` explicitly; `actor?.default_costume`/`actor?.init`/`this?.talk_color ? this.talk_color : COLOR_WHITE` are all the `?.`-as-fallback pattern `Table.get_default` already mitigates (see "No null-safe/optional field access" below), and since it's rebuilt on `getTableField` it'll correctly see delegate-inherited fields too. One separate gap surfaced, deliberately out of scope here: `base_actor._tostring` — Squirrel auto-invokes a table's `_tostring` slot (delegate-aware, like any other field) when converting it to a string, and Zak has nothing equivalent — `displayString` (`../elm-zak/src/Zak/String.elm`) hardcodes `VTable _ -> "<table>"` unconditionally, never consulting the table at all. Not needed yet (nothing currently prints actors) and a genuinely separate feature (a string-conversion hook, not the delegate mechanism itself) — noted here so it isn't lost, not folded into this plan.
  - **Implementation plan, ready to execute as-is when this gets picked up** (spelled out in this much detail so a future pass is just execution, not redesign): `Zak.Runtime`'s `RuntimeError` gets one new no-payload variant, `DelegateCycle` (same shape as `EmptyArray` — nothing to report beyond "this would create a cycle," since the check runs before any mutation). `State` gets `tableDelegates : Dict Int Int`, initialized to `Dict.empty` at the same single seed site `constNames` already is. `getTableField` grows an `Nothing ->` branch: on a field miss, check `Dict.get id state.tableDelegates` before returning `UndefinedField` — if present, recurse `getTableField state (VTable delegateId) field` instead (multi-level for free, via recursion; no cycle guard needed there since `set_delegate` already refuses to create one). `tableSetDelegate`/`tableGetDelegate` go right after `tableClone`: `set_delegate(table, delegate)` walks the *candidate delegate's* own existing chain looking for `table`'s id (catching both the direct self-delegate and an indirect cycle) before writing, `Err DelegateCycle` if found; accepts `VNil` as "remove the delegate" (`Dict.remove`); wrong-type errors follow `tableClone`'s own precedent (`TypeError { expected = "Table", got = other }`, not `NotATable`, since there's no field-name context) with `"Table or nil"` as the second argument's expected-string (precedented already by `TypeError { expected = "Array or Table", got = target }` elsewhere in `Zak.Interpreter`). `get_delegate(table)` returns the delegate `Table` or `VNil` if unset, mirroring Squirrel's own `getdelegate()`. `Table.get_default` gets rewritten to call `getTableField` and only substitute `default` on `Err (UndefinedField _)` specifically, re-raising any other error unchanged (so a non-`Table` target is still a hard `NotATable`, matching its current, already-shipped priority exactly — not softened). Register both new functions in `builtinNatives`'s `Table` list, and add one `describeRuntimeError` case for `DelegateCycle` in `src/Tools/ZakRunner.elm`. Tests land in `../elm-zak/tests/Test/Zak/Table.elm`, a new `describe` block after `clone` (multi-level lookup, own-keys-only `contains`, a local write not going through the chain, `get_delegate`'s `nil`/`Table` cases, both cycle shapes producing the exact `DelegateCycle` error, wrong-type/wrong-count pairs) plus one new case on the existing `get_default` block confirming it now sees a delegated field. Docs: close out this open point (`~~strikethrough~~` + **Resolved:**, the established convention already used for the `const`/`clone` points above) once shipped, new rows in `design/Zak Built-in Functions.md`'s "Table" table and example block, and a new `## Table.set_delegate`/`## Table.get_delegate` pair in `Guide/Table.md` whose example is the actual motivating shape — a shared one-method proto table, an instance delegating to it, called with `self` passed through explicitly — not just a bare field lookup.
* Open point, not yet decided: a real call stack on a `RuntimeError`, not just the one position it already carries. Today, `Zak.Interpreter.execStatements`/`tagPosition` tag a failing error with the *innermost* statement's position only, by design — `tagPosition` is a deliberate no-op once an error is already `AtPosition`-wrapped, so a statement failing ten calls deep still surfaces with just its own real position, nothing about the chain of calls that led there. A design pass was carried out (not started, no code touched): a real trace needs one entry per *function-call* frame, not per nested block — an error three `if`/`while` levels deep inside one function should still show just that function's own one line, matching `tagPosition`'s existing guard exactly, not a separate entry per block. That means the accumulation has to happen specifically where `callFunction` crosses into a `VFunction` body, not generically in `execStatements`. The shape worked out: a new `RuntimeError` constructor, a bare marker with no payload of its own (tentatively `FrameBoundary RuntimeError`), wrapped unconditionally around the callee's own result every time `callFunction`'s `VFunction` branch returns an error — this resets `tagPosition`'s existing guard for the *next* enclosing `execStatements` (since the error's outermost shape is no longer bare `AtPosition`), giving exactly one position per call frame once unwound, with `Zak.Runtime` gaining a `stackTrace : RuntimeError -> ( List Position, RuntimeError )` walk to extract them (innermost first) for `Tools/ZakRunner` to render as a real trace. **Deferred, not because the mechanism doesn't work — it does — but because adding a whole new `RuntimeError` constructor purely to serve as an internal wrapping marker (never itself shown to a script, never matched on for its own sake) reads as more machinery than the value justifies right now.** If picked up again, the design above is a reasonable starting point, though a version that doesn't need a dedicated marker constructor at all — e.g. an explicit `State.callStack` side-field, pushed/popped around `callFunction`'s own `VFunction` branch and snapshotted into the error the moment it's first created, the same "narrow `Dict`/`List`-shaped side-field" pattern `constNames`/`tableDelegates` already use elsewhere — might read as less invasive than a new leaf-error-adjacent type and is worth weighing against the approach above before committing to either. Also flagged during this pass, independent of which mechanism gets picked: a `Position` is just `{ row, col }` relative to whichever source text produced it, with no filename tracking anywhere in the lex/parse/AST pipeline — a call chain that stays within one `run`/`runIncremental` call is unambiguous, but one that crosses `Engine.Boot.sourceUrls` file boundaries (a function defined in one `.zak` file, called from another) would show frames whose positions are relative to *different* files' text with nothing in the trace saying which is which. A separate, bigger piece of work if it ever needs solving, not part of this one.

## Validating against a real Dinky file

To sanity-check the language against something real rather than hypothetical, `design/Bank.dinky` (a real room script from DeloresDev) was ported by hand to `design/Bank.zak`, translating construct-for-construct rather than simplifying anything away. Five genuine language gaps came out of it, plus confirmation that several already-settled decisions hold up under a real file, not just isolated examples.

### Gaps found

**No default parameter values, and no variable arity.** Dinky's `enter = function(from_door=null) { ... }` has no Zak equivalent — calling a function with the wrong argument count is always a hard `WrongArgCount` error (see "Functions in depth"), and there's no way to mark a parameter optional. The only port available was making `from_door` mandatory and requiring the engine to always pass something, `nil` when arriving without a door. This is the most consequential of the four: a room's `enter` hook wanting an optional argument is a structural pattern for this kind of engine (arriving through a door vs. arriving by teleport/game start), not a corner case. **Mitigated:** default parameter values now exist (see "Functions in depth"), matching Squirrel's own positional-fill-only semantics — no keyword-argument calling syntax, and only a *trailing* run of parameters may have defaults, both confirmed directly against real Squirrel rather than assumed. One deliberate departure from Squirrel: a skipped default is evaluated fresh on every call that needs it, in the function's enclosing scope, rather than once at definition time — Squirrel's actual behavior was confirmed to share a single mutable default value (e.g. `baz=[]`) across every call that omits it, the same "mutable default argument" gotcha Python is well known for; Zak deliberately avoids importing it. Variable arity is still open — this only closes the default-values half of the gap.

**No null-safe/optional field access**, matching Squirrel's `?.`/`?[]`. Dinky's `stopSound(this?._soundid)` tolerates a field that was never set, returning `nil` instead of erroring. Zak's `.field` read has no such mode — `self.soundid` is a hard `UndefinedField` error (see "Tables") if `soundid` was never assigned at all, not just falsy/absent. The workaround is declaring the field as `nil` up front in the object literal (per "Nil" above: "if you want something to start out empty, write `= nil` yourself") — which works, but only because it was caught; a naive line-by-line translation would have shipped a script that crashes the first time it runs, before whichever branch sets the field first executes. **Mitigated:** `Table.get_default(table, name, default)` (see `design/Zak Built-in Functions.md`'s "Table" section) now covers exactly this case as a built-in function rather than new operator syntax, per Zak's own design goal of preferring the former — `Table.get_default(self, "soundid", nil)` returns `nil` for an unset `soundid` with no upfront `= nil` declaration needed at all. `Table.contains(table, name)` covers the sibling case of testing presence to branch on, rather than substituting a fallback value. Not a full port of `?.`/`?[]`'s syntax (there's still no single operator that chains through several possibly-missing levels at once, `a?.b?.c`), but the specific failure mode this gap called out — a script crashing on first run because a field wasn't pre-declared — no longer needs a workaround.

**No leading-underscore identifiers.** ~~Dinky's pervasive "private field" convention (`_soundid`, and — per `design/Dinky Findings.md`'s own inventory analysis — `_key`, `_is_inventory`, `_known_verbs` elsewhere in the same codebase) isn't expressible at all: a Zak identifier must *start* with a letter (see "Identifiers and reserved words"). Purely mechanical to work around (rename), but worth having on record since it's a pervasive naming convention in the actual porting target, not a one-off.~~ **Resolved:** identifiers may now start with `_` (see "Identifiers and reserved words"), matching Dinky's own convention directly — `Bank.zak`'s `soundid` field has been renamed back to `_soundid`, and no workaround is needed for this pattern going forward.

**No lazy/deferred-value construct**, matching Dinky's `@expr` sugar. `to_door = @MainStreet.bankDoor` wraps the expression in an implicit zero-argument closure evaluated later, specifically to forward-reference a room that may not be loaded yet. The closest Zak equivalent is an explicit function literal — but that changes the calling *convention*, not just the syntax: whatever reads `to_door` has to know to call it (`front_door.to_door()`) rather than read it as a plain field.

**No multi-line array/table literals, calls, or parameter lists.** Found later than the rest of this list — this file was ported and reviewed by inspection, not actually run through the real parser at the time, and the gap slipped through. Every multi-field `define_object`/`define_room` call in this file spans several lines, one field per line — the only readable way to write one — but the parser rejected all of it: a newline was significant *only* as the statement separator, everywhere, including inside an unclosed `(`/`[`/`{`, where the only thing it could mean is more whitespace. **Resolved:** see "Newlines inside brackets" under "Blocks" above — a newline (and blank lines/comments) inside brackets specifically is now insignificant, the same way it already was at a block's own edges.

### Smaller, stdlib-level notes, not language gaps

* No `Math.random`-equivalent exists yet; the port treated `random(min, max)` as a pretend game-provided function, though it might belong in `Math` instead.
* Dinky allows a bare `function name() { }` declaration directly inside a table literal (used for `stateChange`), alongside `field = function(){}`. Zak only has the latter (a function literal is always an expression assigned to a field) — no capability lost, `state_change = function(self): ... end` covers it identically.
* It would be good to have a `in` operator which works on `Array` and `Table` types and de-sugar to `*.contains`

## Second validation pass: CoronersOffice.dinky

A second real room, ported by hand to `design/CoronersOffice.zak`, same construct-for-construct discipline as the Bank.dinky pass above. Confirms every gap already found there still holds (default parameters, `?.`, `@expr`, multi-line literals) — nothing below repeats those. Three genuinely new findings came out of it, plus one worth watching but not yet confirmed.

### New gaps found

**No increment/decrement operators (`++`/`--`).** `looked_at_trons++` and `++lookin_drawers` have no Zak equivalent — `++` is already taken (string concatenation, see "Math operators"), and there's no prefix/postfix increment of any kind. The only port is spelling it out: `looked_at_trons = looked_at_trons + 1`. Small mechanically, but it's the kind of one-liner that appears constantly in real counter-driven dialogue (`lookAtTrons`'s whole seven-line branch depends on it), so this will keep coming up. **Decided: not pursuing `++`/`--` specifically.** If this gets revisited, compound assignment (`looked_at_trons += 1`) is the preferred shape, not a standalone increment operator — it generalizes to `-=`/`*=`/`/=` too, rather than solving only the by-one case. Not implemented yet either way.

**No `else if`/`elif` chaining.** Confirmed directly against the parser (`Zak/Parser.elm`'s `ifStmt`), not just the language doc: `if ... : ... else: ... end` accepted exactly one `else`, and that `else`'s own block was never itself parsed as another `if` — no chaining production existed at all. A real `if/else if/else if/.../else` ladder (`lookAtTrons`'s own seven-way branch on a monotonically-increasing counter) had to be ported either as deeply nested `if`s (one extra indent level per branch) or, when the conditions are already mutually exclusive by construction, as a flat sequence of independent `if`s with no `else` at all — the technique `CoronersOffice.zak` originally used. **Resolved: `else if` chaining is implemented** (`Zak/Parser.elm`'s `elseBranch`, see "if" above) — parser sugar only, no new `Zak.AST` node and no `Zak.Interpreter` change: `else if cond: ...` desugars straight into a nested `If`, sharing the *one* `end` the outermost `if` consumes, the exact tree hand-nesting `else: if cond: ... end end` would already produce. `CoronersOffice.zak`'s own `look_at_trons` has been rewritten to use a real `else if` chain instead of the flat-sequence workaround.

**Dinky's table-literal scoping reaches sibling fields *and* enclosing tables, not just `this` — Zak has no equivalent at any level, and the port technique differs depending on who controls the call site.** This is the most substantial finding of the two passes so far, bigger than the already-known `this` → explicit `self` conversion. `flickerLight()` takes *no* arguments at all, yet its body bare-references `officeLight`/`coronersGurney` — not `this.officeLight`, just `officeLight`, with no `this.` anywhere in the function. That's Squirrel's own table-literal scoping: a function defined as a field of a table literal gets *every sibling field of that table* in scope unqualified, not just an explicit receiver. It goes a level further still: `officeLight`'s own `stateChange`, nested two levels deep (room → `officeLight` → `stateChange`), bare-references both its *own* table's field (`state`) and the outer *room's* field (`coronersGurney`) at once — genuine multi-level lexical reach through nested table literals, not single-level.

Zak closures have none of this: a function only ever sees its own captured `let`-scope plus its own explicit parameters, never "whatever table it happens to be stored in," at any nesting depth. Two different port techniques came out of working through this, depending on who calls the function:
- **When the caller is other room/object code you're also porting** (`flickerLight`/`lookAtTrons`/`addCoronerDrawerVerbs`, all called from `enter` or from each other): thread `self` explicitly through every one of them, not just the recognized hook names (`enter`/`exit`/`verb_*`) — and have every call site pass it along (`self.flicker_light(self)`).
- **When the caller is the engine itself, invoking a lifecycle hook you don't control the call site for** (`officeLight.stateChange`, presumably invoked automatically whenever that object's state changes, the same way `_enterObject` already auto-invokes `triggerEnter`/`init`): there's no call site to thread an extra "room" parameter through at all. The port instead reaches the room through its own top-level `let CoronersOffice = ...` binding directly — the closure resolves that name when it actually *runs*, long after loading finishes, exactly the same deferred-resolution trick `to_door`'s cross-room reference already relies on (`design/Bank.zak`'s own `@expr` note) — just applied to a room reaching back into *itself*, which the Bank.dinky pass never had occasion to need since nothing there had an engine-invoked hook reaching for room-level state.

**Worth watching, not confirmed:** `verb_lookat`/`verb_lookin` both declare a `use_with=null` parameter that's never actually read in either body. Possibly a hint that the real engine passes an optional "what this was used with" argument to *every* verb handler, not just a dedicated `UseWith`-shaped one the way `Engine.Verb`'s own `UseWith ActorId` currently models it as a wholly separate verb — but one file with an always-unused parameter isn't enough evidence to act on. `CoronersOffice.zak` ports these two verbs without a `use_with` parameter at all, since inventing a generic mechanism now, on this little evidence, would be overreach.

**A sharper example of the same nested-scoping finding above, not a separate one:** `verb_lookin`'s own body uses `this.state`/`this?.boris_drawer`/`this.boris_drawer <- YES`/`this.verb_lookat()` throughout — all explicitly drawer-scoped — *except* `++lookin_drawers`/`if (lookin_drawers == 3)`, which are bare. `this` (bound per method-*call*, to whichever drawer invoked it) and Squirrel's lexical table-scoping (resolved at closure-*creation* time, here inside `addCoronerDrawerVerbs`, itself defined inside the room) are two fully independent mechanisms, and this one function exercises both simultaneously: a genuine, shared, room-wide counter across all three drawers (`CoronersOffice.lookin_drawers`), not a per-drawer one, sitting right alongside otherwise-consistent `this.`-scoped drawer state in the same handful of lines. Ported using the same "reach back through the room's own top-level `let` name" technique as `office_light.state_change` above.

## Third validation pass: MainStreet.dinky

A third real room, roughly triple the size of the previous two combined, ported by hand to `design/MainStreet.zak`. Re-confirms `?.`/`@expr`/no-variable-arity/the nested-scoping finding repeatedly (this file leans on all of them far more than either earlier one) — nothing below repeats those, except where a specific real call site sharpens one. Two genuinely new findings, one significant reinforcement of an already-flagged-but-thin one, and a syntax rule change (unrelated to this port, caught only because the whole file was actually run through the parser rather than reviewed by inspection — see the "no multi-line literals" gap above for why that discipline matters).

**Caught along the way, not a language gap: trailing commas were removed from the grammar entirely since the last pass** (table/array literals, call arguments, and parameters all now share one `commaSeparated` parser requiring an item after every comma — a trailing one anywhere is a syntax error). `design/CoronersOffice.zak`/`design/Bank.zak` had already been updated to match; this port initially wasn't (written against the older, trailing-comma-tolerant style) and failed to parse at all on the first real run-through, at the very first object literal. Fixed by removing every trailing comma before a closing `}`/`)`/`]` throughout the file. Worth recording here only as a reminder that "looks right by inspection" isn't the same as "actually parses" — exactly what caught the multi-line-literal gap during the very first port, and exactly why every one of these three files gets run through `ZakRunner` for real before being called done, not just read over.

### New gaps found

**No ternary/conditional expression.** `objectTouchable(this, Bank.open ? YES : NO)` and `objectState(this, Bank.open?"gone":"here")` both lean on Squirrel's `cond ? a : b`. Zak has nothing like it, by design, not by oversight — `if` is a *statement*, not an expression, and this manual's own "Statements vs expressions" section already rules out exactly this shape (`x = (if cond: 1 end)` is called out there as deliberately invalid). Two different outcomes came out of porting the two real examples: `Bank.open ? YES : NO` reduces to the condition's own `Bool` value unchanged (`Bank.open` alone, no branching needed at all) — but `Bank.open ? "gone" : "here"` doesn't, since neither string *is* the condition, so that one genuinely needs `let state = "here" \n if Bank.open: state = "gone" end` before the call. Worth knowing which of the two shapes a given ternary is before assuming either port technique applies — collapsing a real branch to a bare condition read, or the reverse, are both real mistakes a mechanical port could make.

**A third distinct auto-invoked lifecycle hook shape: per-*object* `function enter()`, rerun on every room entry.** Distinct from both hooks found so far — `init` (`design/CoronersOffice.zak`'s own finding: called once, at load time) and the implicit trigger/state-change hooks (`triggerEnter`/`triggerLeave`/`stateChange`, called on a specific game event). `fireHydrant`/`bankDoor`/`bankDoorSign` each declare their own `function enter()`, distinct from the *room's* own `enter` (which already exists and is designed) — presumably re-run every time the *room* is entered, exactly matching the room-level hook's own timing, just scoped to one object instead of the whole room. Extends the already-known "no sound-trigger/init/endYack-style lifecycle hooks exist on the Elm `Script` type at all yet" open point (`design/Engine Implementation.md`) with a third concrete shape design work will eventually need to account for, alongside the other two. Ported as a commented-out stub on each object (matching how `design/CoronersOffice.zak` already handles `init` — no engine-side caller exists for any of these three hook shapes yet).

### Reinforced, not new

**The `use_with`/`noun2` "every verb might get an extra argument" question — a second, independent piece of evidence.** `design/CoronersOffice.zak`'s port flagged an always-*unused* `use_with=null` parameter on two verb handlers as "worth watching, not confirmed." This file adds a second, different data point: `VERB_OK(loosen) { return !isWaterSource && noun2 == Inventory.screwdriver }` — a bare `noun2` global, *actually read* this time, naming "the second object involved in a potential Use-With interaction," available to a verb's *availability gate* without being declared as a parameter anywhere. Two independent real files now show the engine making some notion of "what this was used with" available beyond `Engine.Verb`'s own dedicated `UseWith ActorId` variant — still not enough to design against confidently (one file never reads it, this one reads it from a bare global rather than a parameter, so the exact mechanism is still unclear), but the pattern itself is looking less like a coincidence with each file. `design/MainStreet.zak` ports `VERB_OK`'s own gate functions with an explicit `noun2` parameter (a port guess, consistent with Zak's own "explicit over implicit" design goal) rather than guessing at a bare global — flagged in the port itself as exactly that, a guess, not a confirmed shape.

**`and`/`or` require a real `Bool` operand, confirmed directly against the interpreter — no truthy-number coercion the way Squirrel's `smell_count && isWaterSource` relies on.** `VERB_OK(smell) { return smell_count && isWaterSource }` treats `smell_count` (a `Number`) as truthy/falsy directly, Squirrel's own C-derived "any nonzero value is true" rule. `Zak/Interpreter.elm`'s own `and`/`or` evaluation raises `TypeError { expected = "Bool", ... }` on anything else — confirmed in the source, not assumed from the "no coercion" design goal alone. Not a new restriction (matches `if`'s own already-documented "must evaluate to a `Bool`," and the same no-coercion stance `++`/comparisons already have), just the first real content that happened to exercise a number specifically where Squirrel's own looser rule would have let it through silently. Ported as `smell_count > 0 and is_water_source` — spelling out what the truthiness check actually meant, the same technique `!isWaterSource` already needed (`not`, not a numeric negation).

**Variable arity is still the open half of the default-parameters gap, and this file shows why it isn't just a theoretical corner.** `heardAbout("ai")` (`design/CoronersOffice.dinky`, one argument) versus `heardAbout("hydrant", YES, YES)` (this file, three) — the same native, called with a different argument count in two different real rooms. Default parameter *values* (resolved since the last pass) only cover a fixed, declared set of optional trailing parameters; they don't let a function accept a genuinely open-ended number of arguments the way `heardAbout` apparently does across real content. Not re-designing this here — `design/Zak Language Implementation.md`'s own gap entry above already calls this half still open — just recording that it's a real, load-bearing pattern in the porting target, not a one-off.
