# About Zak, the scripting language

This is a on-going draft about **Zak** (named after Zak McKracken), the script language already mentioned in the Overview.md file. I'm going to likely update this dococument often with usage examples. You should derive the most up-to-date EBNF syntax and write the corresponding Elm code and tests to match such EBNF, like shown in the Tiny Interpreter series here: https://blog.tinyinterpreters.dev/posts/

Zak will be parsed at startup (so we can easily store the source in a serialized JSON file on disk), evaluated at runtime and dynamically typed.

# An attemot to come up with a usable syntax

The sections below attempt to capture a high-level overview of the language below. It is your duty to formalise into an usable form, report any ambiguity, and discuss with me the fixes. 

## Game logic types 

### Strings

We have strings, both with single and double quotes:

```
'This is also a valid string'
"This is a sample string"
```

Note that you can write quotes and double quotes characters too, by preceding them with a back-slash, like in Elm:

```
"This is a \"quote\" inside a string"
```

And of course, within a string you can escape a back-slash with a another back-slash.

```
"This is a \\ inside a string"
```

The values above map to the `String` Elm type. For completeness these are both valid empty strings:

```
""
''
```

### Numbers 

We have numbers in the game, more precisely floating point numbers:

```
1
1.0
0.99
-5
```

The values above will map to the `Float` Elm type.

### Booleans 

Then we can have booleans: 

```
true
false
```

The values above will map the `Bool` Elm type.

### Nil

Decided: there's a single `nil` literal, representing "no value" — mainly for optional references that have no natural zero value (e.g. a door's `target_door` field before it's linked to another door; none of `""`, `0`, `{}`, `false` fit an entity reference). `==`/`/=` already work across all value types, so `Taylor.target_door /= nil` works with no new operator.

`nil` must always be written explicitly — there is no implicit default. In particular, `let` always requires an initializer (`let name = expr`); `let name` with nothing assigned is not valid syntax. If you want a field or local to start out empty, write `= nil` yourself.

### Lists

Decided: the collection type maps to Elm's `List` (not `Array`) — performance doesn't meaningfully differ at the scale these collections will actually reach (an inventory, a set of dialogue options, a patrol path), and `List` is already the idiom throughout the rest of this codebase (`elm-community/list-extra`, sprite frame lists, `List.Zipper` for animations), so the interpreter's collection value converts to/from existing game data with no friction.

Literal syntax: `[1, 2, 3]`. An empty list can be expressed by `[]`.

Decided: lists are unrestricted/heterogeneous — elements don't need to share a type, e.g. `[1, "hello", true, nil, { x = 1 }]` is valid. This matches every mainstream dynamic language (Python, JS, Ruby, Lua); homogeneous-only lists are a static-typing concern that doesn't apply here. It also composes cleanly with the interpreter's own design: since every value in this dynamically-typed language is some variant of one `Value` type, the list maps to Elm's `List Value` — homogeneous at the Elm level (every element is "a `Value`"), heterogeneous from the script author's point of view.

Open points, not yet decided:

* The language has `while` but no `for` — is manual index-based iteration (`let i = 0; while i < length(items): ... i = i + 1 end`) good enough, or do we want a dedicated loop construct?
* Add a Python-like iterator (e.g. `for item in items: ... end`) rather than (or in addition to) index-based `while` loops.

### Functions 

User can define custom functions, which are values too, with zero or more arguments like this:

```
function(arg1, arg2, ...):
    expr-block
end
```

Functions are by default anonymous but you can assign them to a label via a `let` statement. See below.

Decided: a function bound via `let name = function(...): ... end` can reference its own name inside its own body, so direct recursion works out of the box.

Decided: a `return expr` statement, valid only inside a function body, immediately exits the enclosing function call with `expr`'s value — it can appear anywhere in the body (e.g. nested inside `if`/`while`, for early-exit/guard-clause style), not just as the last line. A bare `return` (no expression) is sugar for `return nil`. If a function body finishes without ever hitting a `return`, the call evaluates to `nil`.

### Records

A record can be expressed using a pair of curly parens `{` and `}` and a list of its fields separated by commas:  

```
{
    health = 1.0,
    description = "agent Taylor Smith",
    talk_to = function(self):
        say_line(self, "Don't bother me with your stupid chit-chat")
    end,
    look_at = function(self):
        say_line(Ray, "Yep, it's " ++ self.description ++ ".")
    end,
}
```
An empty record can be expressed by `{}`.

Decided: a player-facing verb (look, use, talk-to, pick-up, ...) is just a function-valued field on the actor/object's own record — `talk_to`/`look_at` above are exactly that. There's no separate "verb script" form: when the player invokes a verb, the engine calls that field as a function, passing the actor's own record in as `self`. `self` plays the role SCUMM-8's implicit `me` would have played, but explicit rather than magic.

Decided: records are mutable in place, matching how an actor's fields already behave (`Taylor.some_name = 99` mutates directly, it doesn't rebind a new actor) — this is the JS-object/Lua-table model rather than Elm's immutable-with-update-syntax model. So inside `talk_to = function(self): ... end`, a body like `self.health = self.health - 1` mutates the caller's own record directly.

Later we can define an actor this way using the `define_actor` built-in function: 

```
define_actor("Taylor", { 
    ...fields go here...
})
```

The function adds the actor named after its first argument into the game. 

Decided: `define_actor` (and freely inventing record fields for it) is only valid in a world/actor-definition context — the same place the initial roster of actors and their starting fields gets declared, akin to the "init savegame" described in `design/Overview.md`. It is not callable from a runtime verb script; there, the existing rule still holds — a script cannot invent a new field name on an already-defined actor, it can only read/update fields that were already declared when the actor was defined.

Now suppose you want to check some value for the Taylor record in a game script. You can access its record fields like this: 

```
Taylor.some_name
```

And update a field value like this:

```
Taylor.some_name = 99 
Taylor.some_name = Taylor.some_name + 1  
```

The runtime will take care to do all the look-ups needed to evaluate any field and bail-out and log an error if something fails. 


## Statements vs expressions

Decided: the language has an explicit split between statements and expressions.

**Statements** don't themselves evaluate to a value that's required to go anywhere; they only affect control flow, mutate state, or are run for their side effect:

* `let variable_name = expr`
* `if expr: block (else: block)? end`
* `while expr: block end`
* `return expr` (or bare `return`), valid only inside a function body — see "Functions" above
* an assignment, e.g. `Taylor.some_name = 99`
* a bare expression used standalone as a statement line, its value simply discarded — this covers both a function call kept for its side effect, e.g. `walk_to(Taylor, 100, 200)` or `camera_follow(Taylor)`, and a bare field read, e.g. `Taylor.some_name`
* a `block` is a sequence of statements

**Expressions** evaluate to a value, and are the only thing valid wherever a value is required: assignment right-hand sides, `if`/`while` conditions, and operands of `==`/`/=`/`>`/`<`/`>=`/`<=`:

* literals (`String`, `Float`, `Bool`)
* a field read, e.g. `Taylor.some_name`
* a function call, e.g. `walk_to(Taylor, 100, 200)` — see "Built-in functions" below; a function can return a value, so a call is an expression, not a statement, even though it may also appear standalone as a statement line
* a record literal, e.g. `{ health = 1.0, description = "..." }` — see "Records" above
* a function literal, e.g. `function(self): ... end` — see "Functions" above
* a comparison or arithmetic expression

A pure statement (`if`, `while`, assignment) can never appear where an expression is required — e.g. you cannot write `Taylor.some_name = (if expr: 1 end)`. This is deliberate: it keeps the `==` vs `=` mistake a guaranteed error (assignment has no value to leak into a comparison), and it keeps a one-armed `if` (no `else`) from silently producing a `None`-ish value when its condition is false.

Clarification: player-facing verbs (look, use, talk-to, pick-up, ...) are dispatched when the *player* invokes a verb on that actor/object from the game's verb UI — never by name from inside another script's call/access syntax. There is no naming collision between a function call and a field access: a function call always uses `name(args...)` and a field access always uses `Actor.field_name` — the parens vs. dot distinction disambiguates the two forms syntactically, without needing any load-time lookup.

## Scoping

Decided: every block introduces its own scope — an `if`/`else` branch, a `while` body, a function body, and the top-level script itself are each their own scope, chained to the scope enclosing them. A `let` binding is only visible from its declaration point to the end of the block it's declared in; once that block ends (`end`), the binding is gone. Inner scopes can shadow an outer `let` of the same name for their own duration.

Decided: `let` vs. bare assignment for local names:

* `let name = 123` introduces a **new** binding in the current scope.
* `name = 999` (no `let`) **reassigns** an existing binding, found by walking up the scope chain to the nearest enclosing scope where `name` was declared — the new value can be a different type than before, since the language is dynamically typed.
* `let name = ...` written twice in the *same* scope is an error — you cannot redeclare a name that's already bound there.
* `name = 999` with no reachable prior declaration of `name` is an error.

One subtlety this implies: a `let` written *inside* a `while` body is freshly re-created every iteration. An accumulator meant to persist across iterations must be declared with `let` *before* the loop, then only updated with `=` inside it:

```
let count = 0
while some_condition:
    count = count + 1
end
```

Because functions are first-class values (e.g. stored as a record field like `talk_to`, called later from somewhere else), a function literal captures the scope active where it was *written* (lexical closure) — not the scope of wherever it's eventually called from.

A `let` local is purely transient: it only lives for the duration of one execution of its enclosing block/function, and never persists across separate script runs. This is what distinguishes it from an actor's own fields, which persist on the actor's record across separate verb invocations and across save/load — `let` is scratch space within one run, fields are the only thing carrying state between runs.

## Actor and object access

Actors and objects in the current scene can be addressable directly by their name. Since their name need to be unique across the whole game this gives us the ability to move from one scene or to inventory without any name clashing. 

### Naming actors

As a digression, a scene/actor/object can be named according to these rules: 

* No spaces or tabs between words 
* Starting with a letter, uppercase or lowercase
* Then followed by one o more letters or digits
* Words can be separated by _

So, these are all valid scene/actor/object names:

Taylor
intro_scene
bank123
CityClock

Decided: a name cannot match a reserved word — this includes control-flow keywords (`if`, `else`, `end`, `while`, `and`, `or`, `not`), the boolean literals (`true`, `false`), and any built-in function name (see "Built-in functions" below). Only the structural keywords and operators are special-cased at the tokenizer level, since they're part of the grammar itself; everything else — boolean literals, built-in function names, and author-defined entity names — parses uniformly as a plain identifier. Resolving what an identifier actually refers to, and catching a collision (e.g. an actor named `true` or `walk_to`), happens later as a semantic/load-time check — the same mechanism already used for an actor's own fields — when the game's definitions are loaded, not at parse time.

## Built-in functions

A number of built-in functions can be used to perform action on actors and object, plus changing some global game state like scene and camera. 

Examples: 

```
walk_to(Taylor, 100, 200)
```

This will make actor Taylor to walk from its current position to the given x and y coordinates (where zero is top left scene corner).

```
say_line(Taylor, "Thank you. I’ll ensure the issue is resolved promptly.")
```

This will make actor Taylor to talk while animating his mouth. 

```
camera_follow(Taylor)
```

This will make the camera follow Taylor in its movements. 

As a final example, a function call with no arguments looks like this: 

```
wait_for_message()
```

All the needed functions will roughly map to the SCUMM-8 "functions" listed here:  https://github.com/Liquidream/scumm-8/wiki/SCUMM-8-API%3A-Functions . I image there will be a unified namespace for all the functions in the game: a few built-in and user defined. See "Functions" above for the syntax to define a new user function.

A function _can_ return a value, so it is not a statement. 

Naming rules for functions follows the same naming for objects and actors above.

## Control-flow: conditionals

Something like this I think will suffice. This is a two-branches if:

```
if expr:
    expr-block
else:
    expr-block
end
```

And one-branch if conditional:

```
if expr:
    expr-block
end
```

Note the `:` character to open a new expr-block.

Decided: indentation is purely cosmetic. Blocks are delimited by `:` ... `end`/`else:` regardless of whitespace, so the parser doesn't need to track indentation levels.

## Comparison operators

Equality uses a distinct `==` operator (e.g. `if Taylor.some_name == 99:`), kept separate from the `=` assignment operator used for fields, to avoid ambiguity between a comparison and a mistaken assignment.

Other common comparisons operators are:

```
/=  not equal to
>   greater than
<   lower than
>=  equal or greater than
<=  equal or lower than
```

Decided: inequality is `/=` (not `!=`), matching Elm's own convention — this also avoids mixing a symbol operator (`!`) with the word-based logical operators below.

Decided: `==` and `/=` work across all value types (String, Float, Bool, Record, Function, ...). Ordering operators (`>`, `<`, `>=`, `<=`) are `Float`-only for now.

## Logical operators

Unlike Elm we want to be a little more clear with the naming of these, so:

```
and     logical AND: Returns True if both the operands are true
or      logical OR: Returns True if either of the operands is true
not     logical NOT: Returns True if the operand is false	
```

## Math operators 

No great surprises here: 

```
+   Addition: returns the sum of the operands, es: a+b is 9
-   Subtraction: returns the difference of the values, es: a-b is 5
*   Multiplication:	returns the product of the values, es: a*b is 14
/   Float division: performs division operation and returns a float quotient, es: a / b is 3.5
//  Floor division: performs division operation and returns a float quotient, rounded with "floor" logic 
++  String concatenation, es: "a" ++ "b" is "ab"
```

Decided: negative numbers use a unary `-` prefix operator (e.g. `-5`, `-Taylor.some_name`, `-(a + b)`), distinct from binary subtraction, rather than folding the sign into the number literal itself. This is the standard approach and generalises to any expression, not just literals. It binds tighter than `*`/`/`, so `-5 - 3` parses as `(-5) - 3`. Because function calls use explicit `name(arg1, arg2, ...)` with parens and commas (not whitespace-based juxtaposition like Elm), a negative argument such as `walk_to(Taylor, -50, 200)` stays unambiguous regardless of spacing — unlike Elm itself, where `f -1` is a compile error and must be written `f (-1)`.

## Operator precedence

Decided: precedence and associativity across all operators, low to high (references: Python, Elm, C-family — they all agree on this relative ordering):

| Precedence (low → high) | Operators | Associativity |
|---|---|---|
| 1 (loosest) | `or` | left |
| 2 | `and` | left |
| 3 | `not` (unary) | — |
| 4 | `==` `/=` `>` `<` `>=` `<=` | **non-associative** |
| 5 | `+` `-` `++` (binary) | left |
| 6 | `*` `/` `//` | left |
| 7 (tightest) | unary `-` (negation) | — |

Comparisons are deliberately non-associative rather than chaining Python-style — `a == b == c` is a parse error, not `a == b and b == c`. This matches Elm's own comparison operators and avoids the ambiguity of whether chaining means "AND together" or "evaluate left-to-right against the previous result."

Parenthesized grouping `(expr)` is allowed to override precedence in any expression, not just as part of a function call's argument list, e.g. `-(a + b)`.

Example: `a + b == c and d or not e` parses as `(((a + b) == c) and d) or (not e)`.

## Statement separator

Decided: a newline separates consecutive statements within a block — there is no semicolon. A block is delimited by `:`/`end` as already noted, but within it, each statement occupies its own line.

## Control-flow: looping

Basic looping with condition can be done via `while`:

```
while expr:
    expr-block
end
```

This will loop while the `expr` is evalualed to `true`, otherwise it will exit and proceed to the next script line.

Again, the `:` character to open a new expr-block.

