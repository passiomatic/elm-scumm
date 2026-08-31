module Zak.Interpreter exposing
    ( Value(..)
    , NativeValue(..)
    , RuntimeError(..)
    , Error(..)
    , State
    , allocArrayCell
    , valuesEqual
    , callFunction
    , run
    , runExpr
    )

{-| Evaluates a `Zak.AST` tree produced by `Zak.Parser`. Game-agnostic by
design (per `design/Zak Language Reference.md`'s own scope boundary): the
only built-in values are `true`/`false`/`nil` — everything else (`walk_to`,
`say_line`, ...) is supplied by the caller as native functions passed into
`run`, grouped under `NativeValue` so a whole group of related natives
(e.g. `Zak.Math`'s trig functions) can be seeded as one namespace record
(`Math.cos(1)`) instead of flooding the global scope with every individual
name.
-}

import Array exposing (Array)
import Dict exposing (Dict)
import Zak.AST exposing (AssignTarget(..), BinaryOp(..), Block, Expr(..), PathSegment(..), Statement(..), UnaryOp(..))
import Zak.Parser as Parser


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
their current contents, in `valuesEqual` below.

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


type Error
    = SyntaxError Parser.Error
    | RuntimeError RuntimeError


{-| Describes a native, as supplied to `run`/`runExpr`, before it's been
seeded into the global scope. A `NativeFunction` becomes an ordinary
`VNative`; a `NativeNamespace` becomes a `VRecord` — allocating a real heap
cell for its fields — so a whole group of related natives (`Zak.Math`'s
trig functions, say) can be exposed as one record (`Math.cos(1)`) instead
of each living as its own separate global name. Namespaces can nest
arbitrarily, though nothing needs more than one level yet.

`NativeZakExpr` is for something expressible in Zak itself (e.g. `abs`,
which needs no native code at all — see `Zak.Math`): its source is parsed
and evaluated once, as a single self-contained expression (typically a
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
heap any other way — `Zak.Math`'s natives ignore it and pass it straight
through, but anything working with `Array`/`Record` internals (like the
built-in `Array.*` natives just below) genuinely needs it.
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


{-| What a statement/block execution produced, besides an updated `State`:
either it ran normally, or a `return` was hit and needs to propagate up
through any enclosing `if`/`while` until it reaches the function-call
boundary that should actually receive the value.
-}
type Signal
    = Normal
    | Returning Value



-- ENTRY POINTS


{-| Parse and run a whole program, returning the value of its last `return`
(or `VNil` if it never returns — same convention as a function body). The
top-level script is itself a scope, one level under the primordial scope
holding `natives` plus `true`/`false`/`nil`.
-}
run : Dict String NativeValue -> String -> Result Error Value
run natives source =
    case Parser.parseProgram source of
        Err parserError ->
            Err (SyntaxError parserError)

        Ok program ->
            execBlock globalEnv (initialState natives) program
                |> Result.map (\( signal, _ ) -> signalValue signal)
                |> Result.mapError RuntimeError


{-| Parse and evaluate a single expression — a lighter-weight entry point
than `run`, useful whenever a whole program isn't needed (e.g. testing
arithmetic, comparisons, or a call in isolation).
-}
runExpr : Dict String NativeValue -> String -> Result Error Value
runExpr natives source =
    case Parser.parseExpr source of
        Err parserError ->
            Err (SyntaxError parserError)

        Ok expression ->
            evalExpr globalEnv (initialState natives) expression
                |> Result.map Tuple.first
                |> Result.mapError RuntimeError


{-| The global scope: frame 0, with no parent. Fixed by construction —
`initialState` always allocates the first frame at id 0.
-}
globalEnv : Env
globalEnv =
    Env 0 Nothing


{-| Seeds the global frame with `natives` (resolving each `NativeNamespace`
into a real heap-allocated `VRecord`, and each `NativeZakExpr` by parsing
and evaluating it, along the way), plus `true`/`false`/`nil`. `natives`
is whatever the embedding game chooses to wire up — e.g. `Zak.Math`'s or
`Zak.Array`'s `natives`, merged together by the caller — this module stays
game-agnostic and doesn't seed anything beyond the three literal values
every Zak program gets regardless.
-}
initialState : Dict String NativeValue -> State
initialState natives =
    let
        ( resolvedNatives, state1 ) =
            resolveNatives { heap = Dict.empty, arrayHeap = Dict.empty, nextId = 1 } natives

        globals =
            resolvedNatives
                |> Dict.insert "true" (VBool True)
                |> Dict.insert "false" (VBool False)
                |> Dict.insert "nil" VNil
    in
    { state1 | heap = Dict.insert 0 globals state1.heap }


{-| Resolves a whole `Dict String NativeValue` into the `Dict String Value`
that actually gets seeded into a scope frame — threading `State` through so
each `NativeNamespace` along the way can allocate its own heap cell.
-}
resolveNatives : State -> Dict String NativeValue -> ( Dict String Value, State )
resolveNatives state natives =
    Dict.foldl
        (\name native ( acc, st ) ->
            let
                ( value, st1 ) =
                    resolveNative st native
            in
            ( Dict.insert name value acc, st1 )
        )
        ( Dict.empty, state )
        natives


resolveNative : State -> NativeValue -> ( Value, State )
resolveNative state native =
    case native of
        NativeFunction fn ->
            ( VNative fn, state )

        NativeNamespace fields ->
            let
                ( resolvedFields, state1 ) =
                    resolveNatives state fields

                ( id, state2 ) =
                    allocCell state1
            in
            ( VRecord id, { state2 | heap = Dict.insert id resolvedFields state2.heap } )

        NativeZakExpr source ->
            -- `source` is a fixed, hardcoded constant, not user input — if
            -- it ever fails to parse/evaluate, that's a bug in the native
            -- module that wrote it (e.g. Zak.Math) to fix, not a runtime
            -- condition to recover from, hence the crash rather than
            -- threading another error case through every caller of
            -- `run`/`runExpr`. Evaluating a self-contained function
            -- literal here (before frame 0 is fully populated) is safe:
            -- it only captures `globalEnv`, it doesn't look anything up
            -- in it until the function is actually called later.
            case Parser.parseExpr source of
                Err _ ->
                    Debug.todo ("a NativeZakExpr failed to parse: " ++ source)

                Ok expr ->
                    case evalExpr globalEnv state expr of
                        Ok ( value, state1 ) ->
                            ( value, state1 )

                        Err _ ->
                            Debug.todo ("a NativeZakExpr failed to evaluate: " ++ source)

        NativeConstant value ->
            ( value, state )


signalValue : Signal -> Value
signalValue signal =
    case signal of
        Returning value ->
            value

        Normal ->
            VNil



-- STATEMENTS / BLOCKS


{-| Runs a `Block` in its own fresh scope frame, chained under `parentEnv` —
this is the one place a new scope gets created, used uniformly for an `if`
branch, a `while` body, a function call, and the top-level program alike.
-}
execBlock : Env -> State -> Block -> Result RuntimeError ( Signal, State )
execBlock parentEnv state statements =
    let
        ( frameId, state1 ) =
            allocCell state
    in
    execStatements (Env frameId (Just parentEnv)) state1 statements


execStatements : Env -> State -> Block -> Result RuntimeError ( Signal, State )
execStatements env state statements =
    case statements of
        [] ->
            Ok ( Normal, state )

        statement :: rest ->
            execStatement env state statement
                |> Result.andThen
                    (\( signal, state1 ) ->
                        case signal of
                            Returning _ ->
                                Ok ( signal, state1 )

                            Normal ->
                                execStatements env state1 rest
                    )


execStatement : Env -> State -> Statement -> Result RuntimeError ( Signal, State )
execStatement env state statement =
    case statement of
        Let name valueExpr ->
            evalExpr env state valueExpr
                |> Result.andThen (\( value, state1 ) -> defineVar env state1 name value)
                |> Result.map (\state1 -> ( Normal, state1 ))

        Assign target rhsExpr ->
            evalExpr env state rhsExpr
                |> Result.andThen (\( value, state1 ) -> execAssign env state1 target value)
                |> Result.map (\state1 -> ( Normal, state1 ))

        If condExpr thenBlock maybeElseBlock ->
            evalExpr env state condExpr
                |> Result.andThen
                    (\( condValue, state1 ) ->
                        case condValue of
                            VBool True ->
                                execBlock env state1 thenBlock

                            VBool False ->
                                case maybeElseBlock of
                                    Just elseBlock ->
                                        execBlock env state1 elseBlock

                                    Nothing ->
                                        Ok ( Normal, state1 )

                            _ ->
                                Err (TypeError { expected = "Bool", got = condValue })
                    )

        While condExpr body ->
            execWhile env state condExpr body

        Return maybeExpr ->
            case maybeExpr of
                Nothing ->
                    Ok ( Returning VNil, state )

                Just returnExpr ->
                    evalExpr env state returnExpr
                        |> Result.map (\( value, state1 ) -> ( Returning value, state1 ))

        ExprStatement valueExpr ->
            evalExpr env state valueExpr
                |> Result.map (\( _, state1 ) -> ( Normal, state1 ))


execWhile : Env -> State -> Expr -> Block -> Result RuntimeError ( Signal, State )
execWhile env state condExpr body =
    evalExpr env state condExpr
        |> Result.andThen
            (\( condValue, state1 ) ->
                case condValue of
                    VBool True ->
                        execBlock env state1 body
                            |> Result.andThen
                                (\( signal, state2 ) ->
                                    case signal of
                                        Returning _ ->
                                            Ok ( signal, state2 )

                                        Normal ->
                                            execWhile env state2 condExpr body
                                )

                    VBool False ->
                        Ok ( Normal, state1 )

                    _ ->
                        Err (TypeError { expected = "Bool", got = condValue })
            )


{-| `Taylor.a.b.c = 99` (an `AssignTarget "Taylor" [ FieldSegment "a", ... ]`)
or `matrix[0][1] = 99` (`IndexSegment` steps), freely mixed (`Taylor.items[0]
= key`): with no path, this is a bare-name reassignment; with one, every step
but the last must already resolve to the right kind of value to take the
*next* step on (a record for a `.field` step, an array for a `[index]` step
— no auto-vivification of these intermediate steps, see "Records" in the
reference manual). The *last* step is different for a `.field` step
specifically: it creates the field if it doesn't already exist, the same
targeted-edit-mutates rule `Array.set`/`Array.push` already follow, rather
than requiring it to already be there — a last `[index]` step still has to
be in-bounds, though, since arrays don't grow via assignment (only via
`Array.push`).
-}
execAssign : Env -> State -> AssignTarget -> Value -> Result RuntimeError State
execAssign env state (AssignTarget base segments) value =
    case segments of
        [] ->
            assignVar env state base value

        _ ->
            lookupVar env state base
                |> Result.fromMaybe (UndefinedName base)
                |> Result.andThen (\baseValue -> setPath env state baseValue segments value)


setPath : Env -> State -> Value -> List PathSegment -> Value -> Result RuntimeError State
setPath env state target segments value =
    case segments of
        [ FieldSegment field ] ->
            case target of
                VRecord id ->
                    let
                        recordFields =
                            Dict.get id state.heap |> Maybe.withDefault Dict.empty
                    in
                    Ok { state | heap = Dict.insert id (Dict.insert field value recordFields) state.heap }

                _ ->
                    Err (NotARecord target field)

        FieldSegment field :: rest ->
            case target of
                VRecord id ->
                    case Dict.get id state.heap |> Maybe.andThen (Dict.get field) of
                        Just innerValue ->
                            setPath env state innerValue rest value

                        Nothing ->
                            Err (UndefinedField field)

                _ ->
                    Err (NotARecord target field)

        [ IndexSegment indexExpr ] ->
            evalExpr env state indexExpr
                |> Result.andThen
                    (\( indexValue, state1 ) -> setArrayIndex state1 target indexValue value)

        IndexSegment indexExpr :: rest ->
            evalExpr env state indexExpr
                |> Result.andThen
                    (\( indexValue, state1 ) ->
                        getArrayIndex state1 target indexValue
                            |> Result.andThen (\innerValue -> setPath env state1 innerValue rest value)
                    )

        [] ->
            -- unreachable: execAssign only calls setPath with a non-empty
            -- segment list (an empty one is a bare-name assignment,
            -- handled directly by execAssign without involving this
            -- function at all).
            Err (TypeError { expected = "Array or Record", got = target })


{-| Shared by the `[index]` assignment-target step above and the `Index`
expression case below — same bounds-check and error as `Zak.Array`'s
`get`/`set` natives, but implemented directly against `arrayHeap` rather
than by dispatching through the `Array` native, the same way `.field`
access is a first-class AST case rather than sugar for a hypothetical
`Record.get`, independent of whether a game wires up any natives at all.
-}
getArrayIndex : State -> Value -> Value -> Result RuntimeError Value
getArrayIndex state target indexValue =
    case ( target, indexValue ) of
        ( VArray id, VNumber indexFloat ) ->
            let
                contents =
                    Dict.get id state.arrayHeap |> Maybe.withDefault Array.empty
            in
            case Array.get (round indexFloat) contents of
                Just value ->
                    Ok value

                Nothing ->
                    Err (IndexOutOfBounds { index = indexFloat, length = Array.length contents })

        ( VArray _, _ ) ->
            Err (TypeError { expected = "Number", got = indexValue })

        ( _, _ ) ->
            Err (TypeError { expected = "Array", got = target })


setArrayIndex : State -> Value -> Value -> Value -> Result RuntimeError State
setArrayIndex state target indexValue value =
    case ( target, indexValue ) of
        ( VArray id, VNumber indexFloat ) ->
            let
                contents =
                    Dict.get id state.arrayHeap |> Maybe.withDefault Array.empty

                index =
                    round indexFloat
            in
            if index >= 0 && index < Array.length contents then
                Ok { state | arrayHeap = Dict.insert id (Array.set index value contents) state.arrayHeap }

            else
                Err (IndexOutOfBounds { index = indexFloat, length = Array.length contents })

        ( VArray _, _ ) ->
            Err (TypeError { expected = "Number", got = indexValue })

        ( _, _ ) ->
            Err (TypeError { expected = "Array", got = target })



-- EXPRESSIONS


evalExpr : Env -> State -> Expr -> Result RuntimeError ( Value, State )
evalExpr env state expression =
    case expression of
        StringLiteral s ->
            Ok ( VString s, state )

        NumberLiteral n ->
            Ok ( VNumber n, state )

        Name name ->
            lookupVar env state name
                |> Result.fromMaybe (UndefinedName name)
                |> Result.map (\value -> ( value, state ))

        ArrayLiteral items ->
            evalExprList env state items
                |> Result.map
                    (\( values, state1 ) ->
                        let
                            ( id, state2 ) =
                                allocArrayCell state1 (Array.fromList values)
                        in
                        ( VArray id, state2 )
                    )

        RecordLiteral fields ->
            evalFieldExprs env state fields
                |> Result.map
                    (\( fieldValues, state1 ) ->
                        let
                            ( id, state2 ) =
                                allocCell state1
                        in
                        ( VRecord id, { state2 | heap = Dict.insert id (Dict.fromList fieldValues) state2.heap } )
                    )

        FunctionLiteral params body ->
            Ok ( VFunction params body env, state )

        FieldAccess targetExpr field ->
            evalExpr env state targetExpr
                |> Result.andThen
                    (\( targetValue, state1 ) ->
                        case targetValue of
                            VRecord id ->
                                Dict.get id state1.heap
                                    |> Maybe.andThen (Dict.get field)
                                    |> Result.fromMaybe (UndefinedField field)
                                    |> Result.map (\value -> ( value, state1 ))

                            _ ->
                                Err (NotARecord targetValue field)
                    )

        Index targetExpr indexExpr ->
            evalExpr env state targetExpr
                |> Result.andThen
                    (\( targetValue, state1 ) ->
                        evalExpr env state1 indexExpr
                            |> Result.andThen
                                (\( indexValue, state2 ) ->
                                    getArrayIndex state2 targetValue indexValue
                                        |> Result.map (\value -> ( value, state2 ))
                                )
                    )

        Call calleeExpr argExprs ->
            evalExpr env state calleeExpr
                |> Result.andThen
                    (\( calleeValue, state1 ) ->
                        evalExprList env state1 argExprs
                            |> Result.andThen (\( argValues, state2 ) -> callFunction state2 calleeValue argValues)
                    )

        Unary op operandExpr ->
            evalExpr env state operandExpr
                |> Result.andThen
                    (\( operandValue, state1 ) ->
                        evalUnary op operandValue |> Result.map (\result -> ( result, state1 ))
                    )

        Binary And leftExpr rightExpr ->
            evalShortCircuit env state False leftExpr rightExpr

        Binary Or leftExpr rightExpr ->
            evalShortCircuit env state True leftExpr rightExpr

        Binary op leftExpr rightExpr ->
            evalExpr env state leftExpr
                |> Result.andThen
                    (\( leftValue, state1 ) ->
                        evalExpr env state1 rightExpr
                            |> Result.andThen
                                (\( rightValue, state2 ) ->
                                    evalBinary op leftValue rightValue |> Result.map (\result -> ( result, state2 ))
                                )
                    )


{-| `and`/`or` short-circuit: the right operand is only evaluated if the
left one didn't already decide the answer. `shortCircuitsOn` is the Bool
value that stops evaluation early (`False` for `and`, `True` for `or`).
-}
evalShortCircuit : Env -> State -> Bool -> Expr -> Expr -> Result RuntimeError ( Value, State )
evalShortCircuit env state shortCircuitsOn leftExpr rightExpr =
    evalExpr env state leftExpr
        |> Result.andThen
            (\( leftValue, state1 ) ->
                case leftValue of
                    VBool b ->
                        if b == shortCircuitsOn then
                            Ok ( VBool b, state1 )

                        else
                            evalExpr env state1 rightExpr
                                |> Result.andThen
                                    (\( rightValue, state2 ) ->
                                        case rightValue of
                                            VBool _ ->
                                                Ok ( rightValue, state2 )

                                            _ ->
                                                Err (TypeError { expected = "Bool", got = rightValue })
                                    )

                    _ ->
                        Err (TypeError { expected = "Bool", got = leftValue })
            )


evalExprList : Env -> State -> List Expr -> Result RuntimeError ( List Value, State )
evalExprList env state exprs =
    case exprs of
        [] ->
            Ok ( [], state )

        first :: rest ->
            evalExpr env state first
                |> Result.andThen
                    (\( value, state1 ) ->
                        evalExprList env state1 rest
                            |> Result.map (\( values, state2 ) -> ( value :: values, state2 ))
                    )


evalFieldExprs : Env -> State -> List ( String, Expr ) -> Result RuntimeError ( List ( String, Value ), State )
evalFieldExprs env state fields =
    case fields of
        [] ->
            Ok ( [], state )

        ( name, valueExpr ) :: rest ->
            evalExpr env state valueExpr
                |> Result.andThen
                    (\( value, state1 ) ->
                        evalFieldExprs env state1 rest
                            |> Result.map (\( values, state2 ) -> ( ( name, value ) :: values, state2 ))
                    )


callFunction : State -> Value -> List Value -> Result RuntimeError ( Value, State )
callFunction state callee args =
    case callee of
        VNative fn ->
            fn state args

        VFunction params body closureEnv ->
            if List.length params /= List.length args then
                Err (WrongArgCount { expected = List.length params, got = List.length args })

            else
                let
                    ( frameId, state1 ) =
                        allocCell state

                    callEnv =
                        Env frameId (Just closureEnv)

                    state2 =
                        { state1 | heap = Dict.insert frameId (Dict.fromList (List.map2 Tuple.pair params args)) state1.heap }
                in
                execBlock callEnv state2 body
                    |> Result.map (\( signal, state3 ) -> ( signalValue signal, state3 ))

        _ ->
            Err (NotAFunction callee)


evalUnary : UnaryOp -> Value -> Result RuntimeError Value
evalUnary op value =
    case ( op, value ) of
        ( Negate, VNumber n ) ->
            Ok (VNumber -n)

        ( Negate, _ ) ->
            Err (TypeError { expected = "Number", got = value })

        ( Not, VBool b ) ->
            Ok (VBool (not b))

        ( Not, _ ) ->
            Err (TypeError { expected = "Bool", got = value })


evalBinary : BinaryOp -> Value -> Value -> Result RuntimeError Value
evalBinary op left right =
    case op of
        Add ->
            numberOp (+) left right

        Sub ->
            numberOp (-) left right

        Mul ->
            numberOp (*) left right

        Div ->
            checkedDivide "/" (/) left right

        FloorDiv ->
            checkedDivide "//" (\a b -> toFloat (floor (a / b))) left right

        Concat ->
            stringOp (++) left right

        Eq ->
            Ok (VBool (valuesEqual left right))

        NotEq ->
            Ok (VBool (not (valuesEqual left right)))

        Gt ->
            numberCompare (>) left right

        Lt ->
            numberCompare (<) left right

        GtEq ->
            numberCompare (>=) left right

        LtEq ->
            numberCompare (<=) left right

        And ->
            boolOp (&&) left right

        Or ->
            boolOp (||) left right


numberOp : (Float -> Float -> Float) -> Value -> Value -> Result RuntimeError Value
numberOp f left right =
    case ( left, right ) of
        ( VNumber a, VNumber b ) ->
            Ok (VNumber (f a b))

        ( VNumber _, _ ) ->
            Err (TypeError { expected = "Number", got = right })

        _ ->
            Err (TypeError { expected = "Number", got = left })


{-| Like `numberOp`, but for `/` and `//` specifically: a zero divisor is a
`DivisionByZero` runtime error rather than silently producing `Infinity` or
`NaN` — which matters beyond just this operator, since `NaN` famously isn't
even equal to itself (`NaN == NaN` is `False`, per IEEE 754), which would
otherwise make `valuesEqual` behave surprisingly for any number derived from
a division by zero. Note this can't be written as a `0` pattern match — Elm
doesn't allow pattern-matching a `Float` literal — so it's an explicit `==`
check instead.
-}
checkedDivide : String -> (Float -> Float -> Float) -> Value -> Value -> Result RuntimeError Value
checkedDivide operator f left right =
    case ( left, right ) of
        ( VNumber a, VNumber b ) ->
            if b == 0 then
                Err (DivisionByZero (String.fromFloat a ++ " " ++ operator ++ " 0 is undefined"))

            else
                Ok (VNumber (f a b))

        ( VNumber _, _ ) ->
            Err (TypeError { expected = "Number", got = right })

        _ ->
            Err (TypeError { expected = "Number", got = left })


numberCompare : (Float -> Float -> Bool) -> Value -> Value -> Result RuntimeError Value
numberCompare f left right =
    case ( left, right ) of
        ( VNumber a, VNumber b ) ->
            Ok (VBool (f a b))

        ( VNumber _, _ ) ->
            Err (TypeError { expected = "Number", got = right })

        _ ->
            Err (TypeError { expected = "Number", got = left })


stringOp : (String -> String -> String) -> Value -> Value -> Result RuntimeError Value
stringOp f left right =
    case ( left, right ) of
        ( VString a, VString b ) ->
            Ok (VString (f a b))

        ( VString _, _ ) ->
            Err (TypeError { expected = "String", got = right })

        _ ->
            Err (TypeError { expected = "String", got = left })


boolOp : (Bool -> Bool -> Bool) -> Value -> Value -> Result RuntimeError Value
boolOp f left right =
    case ( left, right ) of
        ( VBool a, VBool b ) ->
            Ok (VBool (f a b))

        ( VBool _, _ ) ->
            Err (TypeError { expected = "Bool", got = right })

        _ ->
            Err (TypeError { expected = "Bool", got = left })


{-| A hand-written equality, rather than Elm's own `==`, because a `Value`
can hold a raw Elm function (`VNative`) — comparing one of those with `==`
crashes at runtime. `VRecord` and `VArray` both compare by heap id
(reference identity, matching how a mutable-in-place value is meant to
behave: "are these the same object", not "do they currently hold equal
contents") — two separately-built arrays with identical elements are *not*
`==` to one another, only an array compared against itself (reached
through two different names, say) is, the same rule records already
follow. Two function values (`VFunction`/`VNative`) are never considered
equal to one another, even to themselves — Zak doesn't give functions an
identity to compare, the same limitation JS/Lua have for
structurally-identical-but-separately-created closures.
-}
valuesEqual : Value -> Value -> Bool
valuesEqual a b =
    case ( a, b ) of
        ( VString x, VString y ) ->
            x == y

        ( VNumber x, VNumber y ) ->
            x == y

        ( VBool x, VBool y ) ->
            x == y

        ( VNil, VNil ) ->
            True

        ( VArray x, VArray y ) ->
            x == y

        ( VRecord x, VRecord y ) ->
            x == y

        _ ->
            False



-- ENVIRONMENT / HEAP


allocCell : State -> ( Int, State )
allocCell state =
    ( state.nextId, { state | heap = Dict.insert state.nextId Dict.empty state.heap, nextId = state.nextId + 1 } )


{-| Like `allocCell`, but for a new `VArray` cell in `arrayHeap` — takes
its initial contents directly, since (unlike a frame or a fresh record)
an array is never allocated empty-then-filled-in.
-}
allocArrayCell : State -> Array Value -> ( Int, State )
allocArrayCell state contents =
    ( state.nextId, { state | arrayHeap = Dict.insert state.nextId contents state.arrayHeap, nextId = state.nextId + 1 } )


lookupVar : Env -> State -> String -> Maybe Value
lookupVar (Env frameId parent) state name =
    case Dict.get frameId state.heap |> Maybe.andThen (Dict.get name) of
        Just value ->
            Just value

        Nothing ->
            parent |> Maybe.andThen (\p -> lookupVar p state name)


{-| `let`: adds a new binding to the *current* frame only — an error if
that exact frame already has one (shadowing an *outer* scope's binding of
the same name is fine, and goes through this same function, since the
current frame starts out empty for a freshly-entered block).
-}
defineVar : Env -> State -> String -> Value -> Result RuntimeError State
defineVar (Env frameId _) state name value =
    let
        frame =
            Dict.get frameId state.heap |> Maybe.withDefault Dict.empty
    in
    if Dict.member name frame then
        Err (AlreadyDefined name)

    else
        Ok { state | heap = Dict.insert frameId (Dict.insert name value frame) state.heap }


{-| Bare `name = expr`: walks outward through the scope chain to the
nearest frame that already has `name`, and updates it there — never
creates a new binding (that's what `let` is for).
-}
assignVar : Env -> State -> String -> Value -> Result RuntimeError State
assignVar (Env frameId parent) state name value =
    let
        frame =
            Dict.get frameId state.heap |> Maybe.withDefault Dict.empty
    in
    if Dict.member name frame then
        Ok { state | heap = Dict.insert frameId (Dict.insert name value frame) state.heap }

    else
        case parent of
            Just p ->
                assignVar p state name value

            Nothing ->
                Err (UndefinedName name)
