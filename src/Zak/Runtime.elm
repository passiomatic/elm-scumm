module Zak.Runtime exposing
    ( Value(..)
    , RuntimeError(..)
    , NativeValue(..)
    , Env(..)
    , State
    , Heap
    , ArrayHeap
    )

{-| The runtime representation `Zak.Interpreter`'s evaluator manipulates
while a program *runs* — as opposed to `Zak.AST`, which represents a
program's *static* structure before anything has executed. Split into its
own module so `Zak.Math`/`Zak.String`/`Zak.Globals` (each of which needs
these types to describe their own natives) and `Zak.Interpreter` (which
needs to import those three, to seed their natives automatically into
`run`/`initialWorld`) don't form a circular import — `Zak.Interpreter`
importing `Zak.Math` while `Zak.Math` imports `Zak.Interpreter` back would
be one, and Elm rejects that outright. This module imports nothing
Zak-specific except `Zak.AST` (for `Block`, in `VFunction` below), so it
can never be part of a cycle itself.

`Env`'s constructor is exposed here (`Env(..)`), unlike `Zak.Interpreter`
which only ever exposed the opaque type name — nothing outside
`Zak.Interpreter` currently constructs an `Env` by hand, so this loses no
real safety today, but it's a convention `Zak.Interpreter` itself relies
on (not a compiler-enforced one) rather than a guarantee.
-}

import Array exposing (Array)
import Dict exposing (Dict)
import Zak.AST exposing (Block)


{-| A runtime value. `VArray`, `VRecord`, and function-call scope frames are
all heap cells (see `Heap`/`arrayHeap` in `State` below) rather than plain
Elm data, because Zak's design needs things Elm's own immutable values can't
give you directly: arrays and records that mutate in place and are shared
wherever they're passed, and a closure whose captured outer-scope variables
stay mutable and shared across every call to that closure (see the
counter-closure example in the reference manual). Mutating "in place" means
replacing that id's entry in the relevant heap threaded through evaluation,
so every `Value` holding that same id observes the change — this is also
why `VArray`/`VRecord` compare by that id (reference identity), not by
their current contents, in `Zak.Interpreter`'s `valuesEqual`.

`VNative` takes `State` because a native function may need heap access
(e.g. any of the `Array.*` natives, which have to read/write `arrayHeap` to
do anything at all) — see `NativeValue`'s own doc for how this threads
through.
-}
type Value
    = VString String
    | VNumber Float
    | VBool Bool
    | VNil
    | VArray Int
    | VRecord Int
    | VFunction (List String) Block Env
    | VNative (State -> List Value -> Result RuntimeError ( Value, State ))


type RuntimeError
    = UndefinedName String
    | AlreadyDefined String
    | UndefinedField String
    | NotARecord Value String
    | NotAFunction Value
    | WrongArgCount { expected : Int, got : Int }
    | TypeError { expected : String, got : Value }
    | DivisionByZero String
    | IndexOutOfBounds { index : Float, length : Int }
    | NotAnInteger { index : Float }
    | EmptyArray


{-| Describes a native, as supplied to `run`/`runExpr`, before it's been
seeded into the global scope. A `NativeFunction` becomes an ordinary
`VNative`; a `NativeNamespace` becomes a `VRecord` — allocating a real heap
cell for its fields — so a whole group of related natives (`Math`'s
trig functions, say) can be exposed as one record (`Math.cos(1)`) instead
of each living as its own separate global name. Namespaces can nest
arbitrarily, though nothing needs more than one level yet.

`NativeZakExpr` is for something expressible in Zak itself (e.g.
`Math.abs`, which needs no native code at all): its source is parsed and
evaluated once, as a single self-contained expression (typically a
function literal), during the same seeding pass as every other entry. This
is what lets a namespace mix native and Zak-defined members and still end
up as one atomically-built record — building `Math.abs` this way, as part
of the same `NativeNamespace` as `Math.cos`, avoids ever needing to add a
field to an already-built record after the fact (which the language
deliberately disallows).

`NativeConstant` is for a plain value that isn't callable at all — a
number like `Math.pi`, say — seeded as-is, with no function-call machinery
involved.

A `NativeFunction` takes `State` (and returns an updated one), unlike a
plain `VFunction` call, because a native written in Elm can't get at the
heap any other way — `Math`'s natives ignore it and pass it straight
through, but anything working with `Array`/`Record` internals (like the
built-in `Array.*` natives in `Zak.Interpreter`) genuinely needs it.
-}
type NativeValue
    = NativeFunction (State -> List Value -> Result RuntimeError ( Value, State ))
    | NativeNamespace (Dict String NativeValue)
    | NativeZakExpr String
    | NativeConstant Value


{-| A scope: the heap id of its own frame, and (unless this is the
outermost scope) the enclosing scope. This is an ordinary, immutable Elm
value — only what's *inside* each frame (in the heap) is mutable; the chain
of *which* frames are nested under which is fixed once a scope is entered.
A closure captures this whole chain, which is what makes lexical scoping
(as opposed to dynamic scoping) work: a `VFunction`'s body always resolves
names against the scope active where it was *written*, never the caller's.
-}
type Env
    = Env Int (Maybe Env)


type alias Heap =
    Dict Int (Dict String Value)


{-| The backing storage for every `VArray` — a separate heap from `Heap`
above since an array cell holds an Elm `Array Value` (indexed by position),
not a `Dict String Value` (indexed by field name) the way a frame/record
cell does. Ids are still drawn from the same `nextId` counter as `Heap`, so
an id always unambiguously means "look in `heap`" or "look in `arrayHeap`"
depending on whether the `Value` holding it is a `VRecord` or a `VArray` —
the two heaps never need to agree on what a given id means to each other.
-}
type alias ArrayHeap =
    Dict Int (Array Value)


type alias State =
    { heap : Heap
    , arrayHeap : ArrayHeap
    , nextId : Int
    }
