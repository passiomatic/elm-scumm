# About the scripting mini language

This is a on-going draft about the script language already mentioned in the Overview.md file. I'm going to likely update this dococument often with usage examples. You should derive the most up-to-date EBNF syntax and write the corresponding Elm code and tests to match such EBNF, like shown in the Tiny Interpreter series here: https://blog.tinyinterpreters.dev/posts/

The scripting language will be parsed at startup (so we can easily store the source in a serialized JSON file on disk), evaluated at runtime and dynamically typed.

# An attemot to come up with a usable syntax

The sections below attempt to capture a high-level overview of the language below. It is your duty to formalise into an usable form, report any ambiguity, and discuss with me trhe fixes. 

## Game logic types 

We have strings, both with single and double quotes:

'This is also a valid string'
"This is a sample string"

Note that you can write quotes and double quotes characters too, by preceding them with a back-slash, like in Elm:

"This is a \"quote\" inside a string"

And of course, within a string you can escape a back-slash with a another back-slash.

"This is a \\ inside a string"

The values above map to the `String` Elm type. For completeness these are both valid empty strings:

""
''

We have numbers in the game, more precisely floating point numbers:

1
1.0
0.99

The values above will map to the `Float` Elm type.

Then we can have booleans: 

true
false

The values above will map the `Bool` Elm type.

Finally we can have "symbols". They are fixed in number. I'll add these later but they are likely be useful game logic stuff (think direction like east, north, etc.). In a sense those `true` and `false` are symbols with Elm's `Bool` type.


## Statements vs expressions

Decided: the language has an explicit split between statements and expressions.

**Statements** don't evaluate to a value; they only affect control flow or mutate state:

* `if expr: block (else: block)? end`
* `while expr: block end`
* a verb call, e.g. `Taylor.walk_to 100 200`
* an assignment, e.g. `Taylor.some_slot = 99`
* a `block` is a sequence of statements

**Expressions** evaluate to a value, and are the only thing valid wherever a value is required: assignment right-hand sides, `if`/`while` conditions, and operands of `==`/`!=`/`>`/`<`/`>=`/`<=`:

* literals (`String`, `Float`, `Bool`, symbols)
* a slot read, e.g. `Taylor.some_slot`
* a comparison or (future) arithmetic expression

A statement can never appear where an expression is required — e.g. you cannot write `Taylor.some_slot = (if expr: 1 end)`. This is deliberate: it keeps the `==` vs `=` mistake a guaranteed error (assignment has no value to leak into a comparison), and it keeps a one-armed `if` (no `else`) from silently producing a `None`-ish value when its condition is false.

This also resolves the earlier "verb call vs. slot read" ambiguity mostly by *position*, not by a semantic dictionary lookup: an access with one or more arguments (`Taylor.walk_to 100 200`) is always a command call (statement). A bare access with zero arguments (`Taylor.some_slot`) is a command call when it stands alone as a full statement line, and a slot read when it appears in expression position.

Clarification: `Taylor.walk_to 100 200` is a call to a **fixed, built-in engine command** (e.g. `walk_to`, `say`, ...) that acts on the `Taylor` actor — it is *not* a lookup into `Taylor`'s `verbs` dictionary. `Actor.verbs`/`Scene`'s equivalent is a completely separate mechanism: it maps player-facing verbs (look, use, talk-to, pick-up, ...) to authored `Script`s, dispatched when the *player* invokes a verb on that actor/object from the game's verb UI — never by name from inside another script's `Ident.ident` call syntax. So there is no naming collision between the two: a load-time check validates a zero-arg bare access against that actor's `slots` dict (for a read), and a command call against the fixed built-in command set — `verbs` never enters into resolving this syntax at all.

## Actor and object access

Actors and objects in the current scene can be addressable directly by their name. Since their name need to be unique across the whole game this gives us the ability to move from one scene or to inventory without any name clashing. 

We can use this syntax to describe which action to perform on an actor or object:

```
SomeActor.some_message arg1 arg2 .. argN
```

A concrete example: 

```
Taylor.walk_to 100 200
Taylor.say "Thank you. I’ll ensure the issue is resolved promptly."
```

It is too early to finalise this syntax. We need to deep-dive and make it right. 

See "Statements vs expressions" above for how a command call and a slot read — which both look like `Ident.ident args...` — get disambiguated. Note `walk_to`/`say` here are built-in engine commands, distinct from the player-facing `verbs` dictionary described under "Using slots" below.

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

Note that you cannot _create_ a new slot name within a script: this to avoid hard-to-find bugs, mismatches due to typos, etc. First create a slot in the editor and then reference or update in the object script.

The runtime will take care to do all the look-ups needed to evaluate any slot and bail-out and log an error if something fails. 

## Verbs

Verb scripts are written by developer in editor, serialized as string, and parsed at startup as a AST `Script` type ready to be evaluated at runtime. 

