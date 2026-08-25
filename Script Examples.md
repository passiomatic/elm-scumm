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

The values above map to the `String` Elm type.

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

Decided: a verb call (`Taylor.walk_to 100 200`) and a slot read (`Taylor.some_slot`) parse identically as `Ident.ident args...` — the grammar stays generic here. Disambiguation happens as a load-time semantic check: once a script is parsed, `field` is resolved against that actor/object's known `verbs` and `slots` dicts (already declared in the editor); it's an error if `field` matches neither or is ambiguous. No syntactic marker (e.g. parens) is needed to tell calls from reads.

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
!=  not equal to
>   greater than
<   lower than
>=  equal or greater than
<=  equal or lower than
```

Decided: `==` and `!=` work across all value types (String, Float, Bool, Symbol, ActorRef, ...). Ordering operators (`>`, `<`, `>=`, `<=`) are `Float`-only for now.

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

