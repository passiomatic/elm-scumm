module Zak.AST exposing
    ( Block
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
    | RecordLiteral (List ( String, Expr ))
    | FunctionLiteral (List String) Block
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
