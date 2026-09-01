module Test.Zak.Parser exposing (suite)

import Expect
import Test exposing (Test, describe, test)
import Zak.AST exposing (AssignTarget(..), BinaryOp(..), Expr(..), PathSegment(..), Statement(..), UnaryOp(..))
import Zak.Parser as P


{-| Table-driven positive/negative case runner (same convention as
`Test.Zak.Lexer`): a `Just` expected value means the input must parse
successfully to that value, `Nothing` means the input must fail to parse.
-}
testValue : (String -> Result e a) -> ( String, Maybe a ) -> Test
testValue run ( input, expected ) =
    test (Debug.toString input) <|
        \_ ->
            case ( run input, expected ) of
                ( Ok actual, Just wanted ) ->
                    Expect.equal wanted actual

                ( Ok actual, Nothing ) ->
                    Expect.fail ("expected a parse failure, but got: " ++ Debug.toString actual)

                ( Err _, Nothing ) ->
                    Expect.pass

                ( Err err, Just wanted ) ->
                    Expect.fail
                        ("expected "
                            ++ Debug.toString wanted
                            ++ ", but parsing failed: "
                            ++ Debug.toString err
                        )


suite : Test
suite =
    describe "Zak.Parser"
        [ describe "expr: literals" <|
            List.map (testValue P.parseExpr)
                [ ( "1", Just (NumberLiteral 1) )
                , ( "0.99", Just (NumberLiteral 0.99) )

                -- parseExpr must tolerate leading whitespace/newlines, same
                -- as parseProgram already does via `block`'s own leading
                -- P.spaces — a real gap until this was fixed
                , ( "  1", Just (NumberLiteral 1) )
                , ( "\n\n  1", Just (NumberLiteral 1) )
                , ( "\"hi\"", Just (StringLiteral "hi") )
                , ( "'hi'", Just (StringLiteral "hi") )
                , ( "Taylor", Just (Name "Taylor") )
                , ( "[]", Just (ArrayLiteral []) )
                , ( "[1, 2, 3]", Just (ArrayLiteral [ NumberLiteral 1, NumberLiteral 2, NumberLiteral 3 ]) )
                , ( "[1, 2, 3,]", Just (ArrayLiteral [ NumberLiteral 1, NumberLiteral 2, NumberLiteral 3 ]) )
                , ( "{}", Just (RecordLiteral []) )
                , ( "{ x = 1 }", Just (RecordLiteral [ ( "x", NumberLiteral 1 ) ]) )
                , ( "{ x = 1, y = 2 }", Just (RecordLiteral [ ( "x", NumberLiteral 1 ), ( "y", NumberLiteral 2 ) ]) )
                , ( "{ x = 1, y = 2, }", Just (RecordLiteral [ ( "x", NumberLiteral 1 ), ( "y", NumberLiteral 2 ) ]) )
                , ( "nil", Just (Name "nil") )
                , ( "true", Just (Name "true") )
                , ( "foo?", Just (Name "foo?") )
                , ( "empty?", Just (Name "empty?") )
                , ( "push!", Just (Name "push!") )
                ]
        , describe "expr: field access and calls" <|
            List.map (testValue P.parseExpr)
                [ ( "Taylor.health", Just (FieldAccess (Name "Taylor") "health") )
                , ( "Taylor.a.b.c", Just (FieldAccess (FieldAccess (FieldAccess (Name "Taylor") "a") "b") "c") )
                , ( "Taylor.empty?", Just (FieldAccess (Name "Taylor") "empty?") )
                , ( "Array.set!", Just (FieldAccess (Name "Array") "set!") )
                , ( "is_valid?(Taylor)", Just (Call (Name "is_valid?") [ Name "Taylor" ]) )
                , ( "Array.set!(0, 99, a)"
                  , Just (Call (FieldAccess (Name "Array") "set!") [ NumberLiteral 0, NumberLiteral 99, Name "a" ])
                  )
                , ( "walk_to()", Just (Call (Name "walk_to") []) )
                , ( "walk_to(Taylor, 100, 200)"
                  , Just (Call (Name "walk_to") [ Name "Taylor", NumberLiteral 100, NumberLiteral 200 ])
                  )
                , ( "walk_to(Taylor, 100, 200,)"
                  , Just (Call (Name "walk_to") [ Name "Taylor", NumberLiteral 100, NumberLiteral 200 ])
                  )
                , ( "make_counter()()", Just (Call (Call (Name "make_counter") []) []) )
                ]
        , describe "expr: unary" <|
            List.map (testValue P.parseExpr)
                [ ( "-5", Just (Unary Negate (NumberLiteral 5)) )
                , ( "- - 5", Just (Unary Negate (Unary Negate (NumberLiteral 5))) )
                , ( "not true", Just (Unary Not (Name "true")) )
                , ( "not not x", Just (Unary Not (Unary Not (Name "x"))) )
                , ( "-(a + b)", Just (Unary Negate (Binary Add (Name "a") (Name "b"))) )
                ]
        , describe "expr: operator precedence" <|
            List.map (testValue P.parseExpr)
                [ ( "1 + 2 * 3", Just (Binary Add (NumberLiteral 1) (Binary Mul (NumberLiteral 2) (NumberLiteral 3))) )
                , ( "1 * 2 + 3", Just (Binary Add (Binary Mul (NumberLiteral 1) (NumberLiteral 2)) (NumberLiteral 3)) )
                , ( "-5 - 3", Just (Binary Sub (Unary Negate (NumberLiteral 5)) (NumberLiteral 3)) )
                , ( "1 + 2 - 3", Just (Binary Sub (Binary Add (NumberLiteral 1) (NumberLiteral 2)) (NumberLiteral 3)) )
                , ( "2 * 3 // 4", Just (Binary FloorDiv (Binary Mul (NumberLiteral 2) (NumberLiteral 3)) (NumberLiteral 4)) )
                , ( "a == b", Just (Binary Eq (Name "a") (Name "b")) )

                -- non-associative: parseExpr stops after the first
                -- comparison and leaves "== c" unconsumed, same "prefix
                -- parse" behavior as Zak.Lexer's own tests (e.g. "1.0abc").
                -- The program-level test below confirms this is a hard
                -- error once full consumption is required.
                , ( "a == b == c", Just (Binary Eq (Name "a") (Name "b")) )
                , ( "a + b == c and d or not e"
                  , Just
                        (Binary Or
                            (Binary And
                                (Binary Eq (Binary Add (Name "a") (Name "b")) (Name "c"))
                                (Name "d")
                            )
                            (Unary Not (Name "e"))
                        )
                  )
                ]
        , describe "expr: maximal munch" <|
            List.map (testValue P.parseExpr)
                [ ( "1 // 2", Just (Binary FloorDiv (NumberLiteral 1) (NumberLiteral 2)) )
                , ( "1 / 2", Just (Binary Div (NumberLiteral 1) (NumberLiteral 2)) )
                , ( "\"a\" ++ \"b\"", Just (Binary Concat (StringLiteral "a") (StringLiteral "b")) )
                , ( "a /= b", Just (Binary NotEq (Name "a") (Name "b")) )
                , ( "a >= b", Just (Binary GtEq (Name "a") (Name "b")) )
                ]
        , describe "expr: function literal" <|
            List.map (testValue P.parseExpr)
                [ ( "function(): return 1 end", Just (FunctionLiteral [] [ Return (Just (NumberLiteral 1)) ]) )
                , ( "function(a, b): return a + b end"
                  , Just (FunctionLiteral [ "a", "b" ] [ Return (Just (Binary Add (Name "a") (Name "b"))) ])
                  )
                ]
        , describe "expr: array/record literals, call arguments, and grouping tolerate blank lines and comments inside brackets — a newline is only the significant statement separator outside one" <|
            List.map (testValue P.parseExpr)
                [ ( "[\n    1,\n    2,\n]", Just (ArrayLiteral [ NumberLiteral 1, NumberLiteral 2 ]) )
                , ( "{\n    x = 1,\n    y = 2,\n}"
                  , Just (RecordLiteral [ ( "x", NumberLiteral 1 ), ( "y", NumberLiteral 2 ) ])
                  )
                , ( "{\n}", Just (RecordLiteral []) )
                , ( "walk_to(\n    Taylor,\n    100,\n    200,\n)"
                  , Just (Call (Name "walk_to") [ Name "Taylor", NumberLiteral 100, NumberLiteral 200 ])
                  )
                , ( "a[\n    0\n]", Just (Index (Name "a") (NumberLiteral 0)) )
                , ( "(\n    1 + 2\n)", Just (Binary Add (NumberLiteral 1) (NumberLiteral 2)) )

                -- blank lines and a comment together, matching how a real
                -- multi-line define_actor/define_object call is actually
                -- written in design/Bank.zak
                , ( """define_actor("Taylor", {
    # a comment on its own line
    health = 100,

    talk_to = function(self):
        return self.health
    end,
})"""
                  , Just
                        (Call (Name "define_actor")
                            [ StringLiteral "Taylor"
                            , RecordLiteral
                                [ ( "health", NumberLiteral 100 )
                                , ( "talk_to", FunctionLiteral [ "self" ] [ Return (Just (FieldAccess (Name "self") "health")) ] )
                                ]
                            ]
                        )
                  )
                ]
        , describe "statement: let" <|
            List.map (testValue P.parseProgram)
                [ ( "let x = 1", Just [ Let "x" (NumberLiteral 1) ] )
                , ( "let x = 1 + 2", Just [ Let "x" (Binary Add (NumberLiteral 1) (NumberLiteral 2)) ] )

                -- true/false/nil are ordinary pre-bound values, not reserved
                -- words, so a script can legally shadow them with its own
                -- let (see "Identifiers and reserved words" in the
                -- reference manual) — this must succeed, not fail.
                , ( "let true = 5", Just [ Let "true" (NumberLiteral 5) ] )
                , ( "let if = 5", Nothing )

                -- a trailing "?" is a legal identifier character (see
                -- Zak.Lexer's "identifier" tests) — must flow through the
                -- parser end to end, not just the raw lexeme
                , ( "let empty? = true", Just [ Let "empty?" (Name "true") ] )

                -- a multi-line call as a let's value doesn't leak its new
                -- blank-space tolerance past its own closing bracket — the
                -- very next line is still an ordinary, separate statement,
                -- exactly the shape a real Bank.zak-style room/actor
                -- definition needs (see the "array/record literals..."
                -- describe block above for the expression-level version
                -- of this same fix)
                , ( """let a = define_actor("Taylor", {
    health = 100,
})
let b = 2"""
                  , Just
                        [ Let "a" (Call (Name "define_actor") [ StringLiteral "Taylor", RecordLiteral [ ( "health", NumberLiteral 100 ) ] ])
                        , Let "b" (NumberLiteral 2)
                        ]
                  )

                -- the reserved-word check applies to the whole identifier
                -- including the suffix, so "let?" is not the "let" keyword
                , ( "let let? = 5", Just [ Let "let?" (NumberLiteral 5) ] )
                ]
        , describe "statement: assignment vs expr-statement" <|
            List.map (testValue P.parseProgram)
                [ ( "Taylor.health = 99", Just [ Assign (AssignTarget "Taylor" [ FieldSegment "health" ]) (NumberLiteral 99) ] )
                , ( "Taylor.a.b.c = 99"
                  , Just [ Assign (AssignTarget "Taylor" [ FieldSegment "a", FieldSegment "b", FieldSegment "c" ]) (NumberLiteral 99) ]
                  )
                , ( "Taylor.health", Just [ ExprStatement (FieldAccess (Name "Taylor") "health") ] )
                , ( "ary[0] = 99", Just [ Assign (AssignTarget "ary" [ IndexSegment (NumberLiteral 0) ]) (NumberLiteral 99) ] )
                , ( "matrix[0][1] = 99"
                  , Just
                        [ Assign
                            (AssignTarget "matrix" [ IndexSegment (NumberLiteral 0), IndexSegment (NumberLiteral 1) ])
                            (NumberLiteral 99)
                        ]
                  )
                , ( "Taylor.items[0].name = key"
                  , Just
                        [ Assign
                            (AssignTarget "Taylor" [ FieldSegment "items", IndexSegment (NumberLiteral 0), FieldSegment "name" ])
                            (Name "key")
                        ]
                  )
                , ( "ary[0]", Just [ ExprStatement (Index (Name "ary") (NumberLiteral 0)) ] )
                , ( "walk_to(Taylor, 100, 200)"
                  , Just [ ExprStatement (Call (Name "walk_to") [ Name "Taylor", NumberLiteral 100, NumberLiteral 200 ]) ]
                  )
                , ( "walk_to(Taylor, 100, 200) = 1", Nothing )
                ]
        , describe "statement: if" <|
            List.map (testValue P.parseProgram)
                [ ( "if true:\n    let x = 1\nend"
                  , Just [ If (Name "true") [ Let "x" (NumberLiteral 1) ] Nothing ]
                  )
                , ( "if true:\n    let x = 1\nelse:\n    let x = 2\nend"
                  , Just [ If (Name "true") [ Let "x" (NumberLiteral 1) ] (Just [ Let "x" (NumberLiteral 2) ]) ]
                  )
                , ( "if true: end", Just [ If (Name "true") [] Nothing ] )
                ]
        , describe "statement: while" <|
            List.map (testValue P.parseProgram)
                [ ( "let count = 0\nwhile count < 3:\n    count = count + 1\nend"
                  , Just
                        [ Let "count" (NumberLiteral 0)
                        , While (Binary Lt (Name "count") (NumberLiteral 3))
                            [ Assign (AssignTarget "count" []) (Binary Add (Name "count") (NumberLiteral 1)) ]
                        ]
                  )
                ]
        , describe "statement: for" <|
            List.map (testValue P.parseProgram)
                [ ( "for let x in [1, 2, 3]:\n    let y = x\nend"
                  , Just [ For "x" (ArrayLiteral [ NumberLiteral 1, NumberLiteral 2, NumberLiteral 3 ]) [ Let "y" (Name "x") ] ]
                  )
                , ( "for let x in items:\nend", Just [ For "x" (Name "items") [] ] )

                -- a for body is a loop body too, same as while's
                , ( "for let x in items:\n    break\nend", Just [ For "x" (Name "items") [ Break ] ] )
                , ( "for let x in items:\n    continue\nend", Just [ For "x" (Name "items") [ Continue ] ] )

                -- "for"/"in" are reserved, can't be used as identifiers
                , ( "let for = 1", Nothing )
                , ( "let in = 1", Nothing )

                -- "let" is mandatory, not optional — no bare
                -- "for x in ..." form, unlike JavaScript's for...of, which
                -- allows both a declaration and a bare existing-variable
                -- target (see the language reference's "for" section)
                , ( "for x in items:\nend", Nothing )
                ]
        , describe "statement: break/continue — valid only lexically inside a while/for body" <|
            List.map (testValue P.parseProgram)
                [ ( "while true:\n    break\nend", Just [ While (Name "true") [ Break ] ] )
                , ( "while true:\n    continue\nend", Just [ While (Name "true") [ Continue ] ] )

                -- an `if` doesn't change loop context, so break/continue
                -- inside one nested in a while are still valid
                , ( "while true:\n    if true:\n        break\n    end\nend"
                  , Just [ While (Name "true") [ If (Name "true") [ Break ] Nothing ] ]
                  )

                -- outside any loop at all — a parse error, not a runtime one
                , ( "break", Nothing )
                , ( "continue", Nothing )
                , ( "if true:\n    break\nend", Nothing )

                -- a function literal resets loop context even when the
                -- literal itself is written inside a while — matches
                -- Python/JS treating break/continue as not crossing into a
                -- nested function body
                , ( "while true:\n    let f = function():\n        break\n    end\nend", Nothing )

                -- for establishes loop context exactly the same way while does
                , ( "for let x in items:\n    if true:\n        continue\n    end\nend"
                  , Just [ For "x" (Name "items") [ If (Name "true") [ Continue ] Nothing ] ]
                  )
                , ( "for let x in items:\n    let f = function():\n        break\n    end\nend", Nothing )
                ]
        , describe "statement: return" <|
            List.map (testValue P.parseProgram)
                [ ( "return", Just [ Return Nothing ] )
                , ( "return 1", Just [ Return (Just (NumberLiteral 1)) ] )
                , ( "return -n", Just [ Return (Just (Unary Negate (Name "n"))) ] )
                ]
        , describe "program: statement separation" <|
            List.map (testValue P.parseProgram)
                [ ( "let x = 1\nlet y = 2", Just [ Let "x" (NumberLiteral 1), Let "y" (NumberLiteral 2) ] )
                , ( "let x = 1\n\n\nlet y = 2", Just [ Let "x" (NumberLiteral 1), Let "y" (NumberLiteral 2) ] )
                , ( "\nlet x = 1\n", Just [ Let "x" (NumberLiteral 1) ] )
                , ( "", Just [] )

                -- two statements with no newline between them must fail,
                -- not silently run together or silently drop the second
                , ( "let x = 1 let y = 2", Nothing )
                , ( "Taylor.a = 1 Taylor.b = 2", Nothing )

                -- a full program consisting of just a chained comparison
                -- must fail: parseProgram requires consuming everything
                -- (unlike parseExpr), so the unconsumed "== c" left over
                -- by comparisonExpr's non-associativity is a hard error here.
                , ( "a == b == c", Nothing )
                ]
        , describe "program: end-to-end examples from the reference manual" <|
            List.map (testValue P.parseProgram)
                [ ( """let abs = function(n):
    if n < 0:
        return -n
    end
    return n
end"""
                  , Just
                        [ Let "abs"
                            (FunctionLiteral [ "n" ]
                                [ If (Binary Lt (Name "n") (NumberLiteral 0))
                                    [ Return (Just (Unary Negate (Name "n"))) ]
                                    Nothing
                                , Return (Just (Name "n"))
                                ]
                            )
                        ]
                  )
                , ( """let factorial = function(n):
    if n == 0:
        return 1
    end
    return n * factorial(n - 1)
end"""
                  , Just
                        [ Let "factorial"
                            (FunctionLiteral [ "n" ]
                                [ If (Binary Eq (Name "n") (NumberLiteral 0))
                                    [ Return (Just (NumberLiteral 1)) ]
                                    Nothing
                                , Return (Just (Binary Mul (Name "n") (Call (Name "factorial") [ Binary Sub (Name "n") (NumberLiteral 1) ])))
                                ]
                            )
                        ]
                  )
                ]
        ]
