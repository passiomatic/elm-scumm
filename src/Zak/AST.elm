module Zak.AST exposing
    ( Block
    , Statement(..)
    , AssignTarget(..)
    , Expr(..)
    , UnaryOp(..)
    , BinaryOp(..)
    )

{-| The abstract syntax tree for Zak, mirroring the EBNF grammar in
`design/Zak Language Reference.md`. These are pure type definitions, no
parsing or evaluation logic — that's `Zak.Parser`'s and (eventually)
`Zak.Interpreter`'s job.
-}


{-| A sequence of statements. This is `block ::= { statement }` from the
grammar — it's used both as the top-level program and as the body of an
`if`/`while`/function, since those are all the same grammar rule.
-}
type alias Block =
    List Statement


type Statement
    = Let String Expr
    | Assign AssignTarget Expr
    | If Expr Block (Maybe Block)
    | While Expr Block
    | Return (Maybe Expr)
    | ExprStatement Expr


{-| The left-hand side of an assignment: `assign-target ::= identifier { "."
identifier }`. Kept as its own type (base name + field path), rather than
reusing `Expr`, so an invalid assignment target (e.g. assigning to a
function call) can't be represented at all.
-}
type AssignTarget
    = AssignTarget String (List String)


type Expr
    = StringLiteral String
    | NumberLiteral Float
    | Name String
    | ArrayLiteral (List Expr)
    | RecordLiteral (List ( String, Expr ))
    | FunctionLiteral (List String) Block
    | FieldAccess Expr String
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
