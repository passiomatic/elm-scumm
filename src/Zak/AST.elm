module Zak.AST exposing
    ( Block
    , PositionedStatement
    , Position
    , Statement(..)
    , AssignTarget(..)
    , PathSegment(..)
    , Expr(..)
    , UnaryOp(..)
    , BinaryOp(..)
    )

{-| The abstract syntax tree for Zak, mirroring the EBNF grammar in
`design/Zak Language Implementation.md`. These are pure type definitions, no
parsing or evaluation logic — that's `Zak.Parser`'s and (eventually)
`Zak.Interpreter`'s job.
-}


{-| A sequence of statements, each tagged with where it starts in the
source. This is `block ::= { statement }` from the grammar — it's used
both as the top-level program and as the body of an `if`/`while`/`for`/
function, since those are all the same grammar rule.

`Statement`/`Expr` themselves carry no position at all, deliberately —
see `design/Zak Language Implementation.md`'s notes on runtime error
positions for the full reasoning. Attaching one to every node (would
mean every one of `Statement`'s 9 and `Expr`'s 11 constructors changing
shape) buys precision no reference language's own runtime-error format
actually uses (Lua, Squirrel, and Python's own baseline tracebacks all
report a *line*, never a sub-expression range, confirmed by actually
triggering an error in each, not assumed). Tagging only here, at the
list `Block` already is, gets every statement — including ones nested
inside a loop/conditional/function body, since `If`/`While`/`For`/
`FunctionLiteral` all embed a `Block` — a real position with the
smallest structural change available: nothing about `Statement`'s or
`Expr`'s own constructors changes at all, only what a `Block` holds.
-}
type alias Block =
    List PositionedStatement


{-| One statement, paired with the `Position` it starts at. `Zak.Parser`
captures this via `elm/parser`'s own live row/col tracking (`P.getPosition`
— free, since the parser already maintains this internally for every
`DeadEnd` a *syntax* error would carry); `Zak.Interpreter` reads it back
to tag a `RuntimeError` with *where* it happened, not just what happened.
-}
type alias PositionedStatement =
    { position : Position
    , statement : Statement
    }


{-| A 1-based row/column in the original source — same field names as
`elm/parser`'s own `DeadEnd`, deliberately, so a syntax error and a
runtime error can eventually be formatted through the same
`"row:col: message"` shape rather than two different vocabularies.
-}
type alias Position =
    { row : Int
    , col : Int
    }


type Statement
    = Let String Expr
    | Const String Expr
    | Assign AssignTarget Expr
    | If Expr Block (Maybe Block)
    | While Expr Block
    | For String Expr Block
    | Break
    | Continue
    | Return (Maybe Expr)
    | ExprStatement Expr


{-| The left-hand side of an assignment: a base name plus a chain of
`.field` and `[index]` steps in whatever order they appear — e.g.
`Taylor.items[0].name` is `AssignTarget "Taylor" [ FieldSegment "items",
IndexSegment (NumberLiteral 0), FieldSegment "name" ]`. Kept as its own
type (base name + path), rather than reusing `Expr`, so an invalid
assignment target (e.g. assigning to a function call) can't be represented
at all.
-}
type AssignTarget
    = AssignTarget String (List PathSegment)


type PathSegment
    = FieldSegment String
    | IndexSegment Expr


type Expr
    = StringLiteral String
    | NumberLiteral Float
    | Name String
    | ArrayLiteral (List Expr)
    | TableLiteral (List ( String, Expr ))
    | FunctionLiteral (List ( String, Maybe Expr )) Block
    | FieldAccess Expr String
    | Index Expr Expr
    | Call Expr (List Expr)
    | Unary UnaryOp Expr
    | Binary BinaryOp Expr Expr


type UnaryOp
    = Negate
    | Not


type BinaryOp
    = Add
    | Sub
    | Mul
    | Div
    | FloorDiv
    | Concat
    | Eq
    | NotEq
    | Gt
    | Lt
    | GtEq
    | LtEq
    | And
    | Or
    | In
