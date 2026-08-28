# About the scripting mini language

This is a on-going draft about the script language already mentioned in the Overview.md file. I'm going to likely update this dococument often with usage examples. You should derive the most up-to-date EBNF syntax and write the corresponding Elm code and tests to match such EBNF, like shown in the Tiny Interpreter series here: https://blog.tinyinterpreters.dev/posts/

The scripting language will be parsed at startup (so we can easily store the source in a serialized JSON file on disk), evaluated at runtime and dynamically typed.

# An attemot to come up with a usable syntax

The sections below attempt to capture a high-level overview of the language below. It is your duty to formalise into an usable form, report any ambiguity, and discuss with me trhe fixes. 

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

### Functions 

User can define custom functions, which are values too, with zero or more arguments like this:

```
function(arg1, arg2, ...):
    expr-block
end
```

Functions are by default anonymous but you can assign them to a label via a `let` statement. See below.

Decided: a function bound via `let name = function(...): ... end` can reference its own name inside its own body, so direct recursion works out of the box.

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

Decided: records are mutable in place, matching how actor slots already behave (`Taylor.some_slot = 99` mutates directly, it doesn't rebind a new actor) — this is the JS-object/Lua-table model rather than Elm's immutable-with-update-syntax model. So inside `talk_to = function(self): ... end`, a body like `self.health = self.health - 1` mutates the caller's own record directly.

Later we can define an actor this way using the `define_actor` built-in function: 

```
define_actor("Taylor", { 
    ...fields go here...
})
```

The function adds the actor named after its first argument into the game. 

Decided: `define_actor` (and freely inventing record fields for it) is only valid in a world/actor-definition context — the same place the initial roster of actors and their starting fields gets declared, akin to the "init savegame" described in `design/Overview.md`. It is not callable from a runtime verb script; there, the existing rule still holds — a script cannot invent a new slot name on an already-defined actor, it can only read/update slots that were already declared when the actor was defined.

### Symbols

Finally we can have "symbols". 

Decided: a symbol is a literal of some small, closed Elm union type — `Bool` (`true`/`false`) is just the first instance of this general pattern, not a special case. Any other small enum-like Elm type can contribute its own literal keywords the same way, lowercased from its Elm constructor name (`True` → `true`, `False` → `false`). Concrete example: `src/Direction.elm`'s `Direction = North | East | South | West` gives us the symbols `north`, `east`, `south`, `west`, e.g. `Actor123.direction = north`. The symbol vocabulary is open-ended — more union types can be exposed to the language later the same way — but it is always finite and always backed by an existing Elm type, never freeform.

All built-in symbols join the same reserved-word list as keywords and built-in function names (see "Naming actors" below): together, built-in functions and built-in symbols form one fixed, closed vocabulary that's off-limits for actor/object/scene names, kept separate from that open, author-chosen namespace.


## Statements vs expressions

Decided: the language has an explicit split between statements and expressions.

**Statements** don't themselves evaluate to a value that's required to go anywhere; they only affect control flow, mutate state, or are run for their side effect:

* `let variable_name = expr`
* `if expr: block (else: block)? end`
* `while expr: block end`
* an assignment, e.g. `Taylor.some_slot = 99`
* a bare expression used standalone as a statement line, its value simply discarded — this covers both a function call kept for its side effect, e.g. `walk_to(Taylor, 100, 200)` or `camera_follow(Taylor)`, and a bare slot read, e.g. `Taylor.some_slot`
* a `block` is a sequence of statements

**Expressions** evaluate to a value, and are the only thing valid wherever a value is required: assignment right-hand sides, `if`/`while` conditions, and operands of `==`/`/=`/`>`/`<`/`>=`/`<=`:

* literals (`String`, `Float`, `Bool`, symbols)
* a slot read, e.g. `Taylor.some_slot`
* a function call, e.g. `walk_to(Taylor, 100, 200)` — see "Built-in functions" below; a function can return a value, so a call is an expression, not a statement, even though it may also appear standalone as a statement line
* a record literal, e.g. `{ health = 1.0, description = "..." }` — see "Records" above
* a function literal, e.g. `function(self): ... end` — see "Functions" above
* a comparison or arithmetic expression

A pure statement (`if`, `while`, assignment) can never appear where an expression is required — e.g. you cannot write `Taylor.some_slot = (if expr: 1 end)`. This is deliberate: it keeps the `==` vs `=` mistake a guaranteed error (assignment has no value to leak into a comparison), and it keeps a one-armed `if` (no `else`) from silently producing a `None`-ish value when its condition is false.

Clarification: `Actor.verbs`/`Scene`'s maps player-facing verbs (look, use, talk-to, pick-up, ...) to authored `Script`s, dispatched when the *player* invokes a verb on that actor/object from the game's verb UI — never by name from inside another script's call/access syntax. There is no naming collision between the two: a function call always uses `name(args...)` and a slot access always uses `Actor.slot_name` — the parens vs. dot distinction disambiguates the two forms syntactically, without needing any load-time lookup. `verbs` never enters into resolving this syntax at all.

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

Decided: a name cannot match a reserved word — this includes control-flow keywords (`if`, `else`, `end`, `while`, `and`, `or`, `not`), any built-in symbol (`true`, `false`, `north`, `east`, `south`, `west`, ... — see "Game logic types" above), and any built-in function name (see "Built-in functions" below). Only the structural keywords and operators are special-cased at the tokenizer level, since they're part of the grammar itself; everything else — built-in symbols, built-in function names, and author-defined entity names — parses uniformly as a plain identifier. Resolving what an identifier actually refers to, and catching a collision (e.g. an actor named `north` or `walk_to`), happens later as a semantic/load-time check — the same mechanism already used for slots — when the game's definitions are loaded, not at parse time.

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

Equality uses a distinct `==` operator (e.g. `if Taylor.some_slot == 99:`), kept separate from the `=` assignment operator used for slots below, to avoid ambiguity between a comparison and a mistaken assignment.

Other common comparisons operators are:

```
/=  not equal to
>   greater than
<   lower than
>=  equal or greater than
<=  equal or lower than
```

Decided: inequality is `/=` (not `!=`), matching Elm's own convention — this also avoids mixing a symbol operator (`!`) with the word-based logical operators below.

Decided: `==` and `/=` work across all value types (String, Float, Bool, Symbol, ActorRef, ...). Ordering operators (`>`, `<`, `>=`, `<=`) are `Float`-only for now.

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

Decided: negative numbers use a unary `-` prefix operator (e.g. `-5`, `-Taylor.some_slot`, `-(a + b)`), distinct from binary subtraction, rather than folding the sign into the number literal itself. This is the standard approach and generalises to any expression, not just literals. It binds tighter than `*`/`/`, so `-5 - 3` parses as `(-5) - 3`. Because function calls use explicit `name(arg1, arg2, ...)` with parens and commas (not whitespace-based juxtaposition like Elm), a negative argument such as `walk_to(Taylor, -50, 200)` stays unambiguous regardless of spacing — unlike Elm itself, where `f -1` is a compile error and must be written `f (-1)`.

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

## Using slots: or where to store object "variables"

This is a draft for how I think we should manage any variables in the scripts. Where for variables I mean any value that needs to changed in response to a game logic event and carried along to ensure the story/puzzle proceeds. 

```
type alias Actor = {
    id : ActorId
    , name : String
    , position : Vec2
    , zOrder : Float
    , pivot : Vec2
    , allowsScaling : Bool
    , direction : Direction
    , description : String
    ...other relevant fields...

    , slots: Dict String Slot -- Group tags, stats, and links 
    , verbs: Dict String Script
}

type alias Scene =
    { id : SceneId
    , name: String
    , width : Float
    , height : Float
    , scaling : Scale
    , enter : Script
    , exit : Script
    ...other relevant fields...

    , slots: Dict String Slot -- Group tags, stats, and links like in actors 
    }
```

Slots persists between games sessions an can be mutated across verb execution, so they effectvely carry any game state change. 

You can access actor slots like this: 

```
Taylor.some_slot
```

And update a slot value like this:

```
Taylor.some_slot = 99 
Taylor.some_slot = Taylor.some_slot + 1  
```

The runtime will take care to do all the look-ups needed to evaluate any slot and bail-out and log an error if something fails. 

## Verbs

Verb scripts are written by developer in editor, serialized as string, and parsed at startup as a AST `Script` type ready to be evaluated at runtime. 

