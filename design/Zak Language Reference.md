# Zak language reference

**Zak** (named after Zak McKracken) is a small, dynamically-typed scripting language used to script game logic: what happens when a player looks at, uses, or talks to something, how a scene reacts, how state changes over time. Scripts are plain text, parsed once at startup, and evaluated at runtime — there is no separate compile step and no static type checker. Values carry their own type at runtime, and most operations are checked as they execute rather than in advance.

This manual describes the language itself: its types, operators, bindings, and control flow. Game-specific concepts (scenes, actors, verbs, built-in game functions) only show up here as flavor for examples — they are not part of the language proper.

## Statements vs expressions

The language has an explicit split between **statements** and **expressions**.

A statement is run for what it *does*, not for a value it hands back — nothing in the language ever takes the "result" of a statement and uses it, because a statement doesn't produce one. It only advances control flow, binds or mutates a name, or runs for its side effect. `let`, `if`, `while`, `return`, and assignment are all statements. A sequence of statements is called a *block*.

An expression evaluates to a value, and is the only thing valid wherever a value is required: the right-hand side of an assignment, an `if`/`while` condition, an operand of a comparison, an argument to a function call. Literals, name reads, function calls, record and function literals, and arithmetic/comparison/logical expressions are all expressions.

A statement can never appear where an expression is required. For example, you cannot write `x = (if some_condition: 1 end)` — an `if` with no `else` branch has no value in the untaken case, and assignment itself never produces a value. This is deliberate, and rules out two common mistakes: confusing `=` (assignment) with `==` (comparison), and accidentally treating a control-flow construct as if it produced a value it might not have.

A bare expression is also allowed to stand alone as its own statement line, its value simply discarded — this is how you call a function purely for its side effect, e.g. `some_function(1, 2)` on its own line.

## Built-in types

### Strings

A string literal can use single or double quotes:

```
'This is also a valid string'
"This is a sample string"
```

Use a backslash to include a quote character that would otherwise end the string:

```
"This is a \"quote\" inside a string"
```

And a backslash itself is escaped the same way:

```
"This is a \\ inside a string"
```

Both of these are valid, equivalent empty strings:

```
""
''
```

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

### Nil

`nil` is a single literal value representing "no value." Unlike the other types, it has no natural "empty" counterpart to reach for — it exists specifically for cases where a value is genuinely optional and none of the other types' empty forms (`""`, `0`, `[]`, `{}`, `false`) fit. `==`/`/=` work on `nil` like any other value, so checking for it needs no special syntax:

```
if some_value == nil:
    ...
end
```

`nil` is never produced implicitly — there is no default value for anything. In particular, a `let` binding always requires an initializer; `let name` with nothing assigned is not valid. If you want something to start out empty, write `= nil` yourself.

### Lists

A list is written as a comma-separated sequence of expressions in square brackets:

```
[1, 2, 3]
[]
```

Lists are unrestricted — elements don't need to share a type:

```
[1, "hello", true, nil, { x = 1 }]
```

### Records

A record is a set of named fields, written as a comma-separated sequence of `name = expr` pairs in curly braces:

```
{
    name = "Taylor",
    health = 1.0,
    greet = function(self):
        return "Hi, I'm " ++ self.name
    end,
}
```

```
{}
```

is an empty record.

A field is read and written with dot syntax:

```
Player.health
Player.health = 99
Player.health = Player.health - 1
```

Records are **mutable in place** — assigning to a field mutates the record itself rather than producing a new one. This is the JS-object/Lua-table model, not Elm's immutable-record-with-update-syntax model. A function that receives a record (see "Functions" below) can mutate it directly through whatever name it was passed under.

### Functions

A function literal is written with its parameter list and a block:

```
function(a, b):
    return a + b
end
```

Functions are values like any other — a function literal is an expression, and can be passed around, stored in a record field (as `greet` is, above), or bound to a name:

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

See "Functions in depth" near the end of this manual for return values, recursion, and closures.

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

A `let` binding is transient: it exists only for the current run of its enclosing block or function, and disappears afterward. Anything meant to persist across separate runs of a script has to live somewhere else — a record field, for instance — rather than in a `let`.

### Identifiers and reserved words

A name (for a `let` binding, a function parameter, or anything else user-chosen) starts with a letter and continues with letters, digits, or underscores. It cannot be one of the reserved words: the control-flow keywords (`if`, `else`, `end`, `while`, `return`, `and`, `or`, `not`), the literals `true`/`false`/`nil`, or the name of any built-in function.

## Operators

### Logical operators

```
and     logical AND — true if both operands are true
or      logical OR — true if either operand is true
not     logical NOT — true if the operand is false
```

### Comparison operators

```
==  equal to
/=  not equal to
>   greater than
<   lower than
>=  equal or greater than
<=  equal or lower than
```

`==` and `/=` work across every value type. The ordering operators (`>`, `<`, `>=`, `<=`) are defined for numbers only.

Equality is deliberately spelled `==`, distinct from the `=` used in assignment, so the two can never be confused for one another. Inequality is `/=` (Elm's spelling), rather than `!=`, to avoid mixing a symbol-shaped operator in among the word-based logical operators above.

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

## Control flow

### Blocks

A block is a sequence of statements, each on its own line — there is no semicolon. Indentation is purely cosmetic; a block's actual boundaries are the keywords that open and close it (`:` to open, `end` to close), not whitespace.

### if

```
if some_condition:
    ...
else:
    ...
end
```

The `else:` branch is optional:

```
if some_condition:
    ...
end
```

### while

```
while some_condition:
    ...
end
```

The body runs repeatedly for as long as the condition evaluates to `true`; once it's `false`, execution continues after the loop.

## Operator precedence

Operators bind according to the following table, from loosest (evaluated last) to tightest (evaluated first):

| Precedence (low → high) | Operators | Associativity |
|---|---|---|
| 1 (loosest) | `or` | left |
| 2 | `and` | left |
| 3 | `not` (unary) | — |
| 4 | `==` `/=` `>` `<` `>=` `<=` | **non-associative** |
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
