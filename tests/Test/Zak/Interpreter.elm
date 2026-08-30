module Test.Zak.Interpreter exposing (suite)

import Dict exposing (Dict)
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I exposing (Error(..), NativeValue(..), RuntimeError(..), Value(..))


{-| Table-driven positive/negative case runner (same convention as the
Lexer/Parser test suites): a `Just` expected value means the input must run
successfully to that value, `Nothing` means it must fail (either a syntax
error or a runtime error — this suite doesn't distinguish which, since each
case's comment/grouping already makes that clear).
-}
testValue : (String -> Result e Value) -> ( String, Maybe Value ) -> Test
testValue run ( input, expected ) =
    test (Debug.toString input) <|
        \_ ->
            case ( run input, expected ) of
                ( Ok actual, Just wanted ) ->
                    Expect.equal wanted actual

                ( Ok actual, Nothing ) ->
                    Expect.fail ("expected a failure, but got: " ++ Debug.toString actual)

                ( Err _, Nothing ) ->
                    Expect.pass

                ( Err err, Just wanted ) ->
                    Expect.fail ("expected " ++ Debug.toString wanted ++ ", but failed: " ++ Debug.toString err)


noNatives : Dict String NativeValue
noNatives =
    Dict.empty


suite : Test
suite =
    describe "Zak.Interpreter"
        [ describe "runExpr: literals" <|
            List.map (testValue (I.runExpr noNatives))
                [ ( "1", Just (VNumber 1) )
                , ( "\"hi\"", Just (VString "hi") )
                , ( "true", Just (VBool True) )
                , ( "false", Just (VBool False) )
                , ( "nil", Just VNil )
                -- VArray is a heap cell id now (see "run: Array natives"
                -- below), so an array literal's *value* can no longer be
                -- compared directly — checking its length instead confirms
                -- the literal evaluates and allocates correctly
                , ( "Array.length([1, 2, 3])", Just (VNumber 3) )
                , ( "undefined_name", Nothing )
                ]
        , describe "runExpr: arithmetic" <|
            List.map (testValue (I.runExpr noNatives))
                [ ( "1 + 2", Just (VNumber 3) )
                , ( "2 * 3 + 1", Just (VNumber 7) )
                , ( "1 - 2", Just (VNumber -1) )
                , ( "7 / 2", Just (VNumber 3.5) )
                , ( "7 // 2", Just (VNumber 3) )
                , ( "-5", Just (VNumber -5) )
                , ( "\"a\" ++ \"b\"", Just (VString "ab") )
                , ( "1 + \"a\"", Nothing )
                , ( "\"a\" ++ 1", Nothing )
                , ( "-\"a\"", Nothing )
                ]
        , describe "runExpr: division by zero" <|
            List.map (testValue (I.runExpr noNatives))
                [ ( "1 / 0", Nothing )
                , ( "1 // 0", Nothing )
                , ( "0 / 0", Nothing )
                , ( "1 / 2", Just (VNumber 0.5) )

                -- a runtime error, not a silent NaN/Infinity that would
                -- otherwise make equality behave surprisingly
                , ( "(1 / 0) == (1 / 0)", Nothing )
                ]
        , describe "runExpr: comparisons" <|
            List.map (testValue (I.runExpr noNatives))
                [ ( "1 == 1", Just (VBool True) )
                , ( "1 == 1.0", Just (VBool True) )
                , ( "1 == \"1\"", Just (VBool False) )
                , ( "1 /= 2", Just (VBool True) )
                , ( "\"a\" == \"a\"", Just (VBool True) )
                , ( "nil == nil", Just (VBool True) )
                , ( "1 < 2", Just (VBool True) )
                , ( "2 <= 2", Just (VBool True) )
                , ( "\"a\" < \"b\"", Nothing )
                ]
        , describe "runExpr: logical operators short-circuit" <|
            List.map (testValue (I.runExpr noNatives))
                [ ( "true and true", Just (VBool True) )
                , ( "true and false", Just (VBool False) )
                , ( "false and true", Just (VBool False) )
                , ( "true or false", Just (VBool True) )
                , ( "false or false", Just (VBool False) )
                , ( "not true", Just (VBool False) )

                -- short-circuit: the right side is never evaluated, so an
                -- undefined name there doesn't cause a failure
                , ( "false and undefined_name", Just (VBool False) )
                , ( "true or undefined_name", Just (VBool True) )

                -- but when the left side doesn't decide it, the right side
                -- both runs AND is required
                , ( "true and undefined_name", Nothing )
                , ( "false or undefined_name", Nothing )
                , ( "1 and true", Nothing )
                ]
        , describe "runExpr: records" <|
            List.map (testValue (I.runExpr noNatives))
                [ ( "{ x = 1 }.x", Just (VNumber 1) )
                , ( "{ x = 1, y = 2 }.y", Just (VNumber 2) )
                , ( "{ x = { y = 5 } }.x.y", Just (VNumber 5) )
                , ( "{}.x", Nothing )
                , ( "1.x", Nothing )
                ]
        , describe "runExpr: function calls" <|
            List.map (testValue (I.runExpr noNatives))
                [ ( "function(a, b): return a + b end(1, 2)", Just (VNumber 3) )
                , ( "function(): return 1 end()", Just (VNumber 1) )

                -- no explicit return -> nil
                , ( "function(): let x = 1 end()", Just VNil )

                -- wrong arity
                , ( "function(a, b): return a + b end(1)", Nothing )

                -- calling a non-function
                , ( "(1)(2)", Nothing )
                ]
        , describe "run: records mutate in place" <|
            List.map (testValue (I.run noNatives))
                [ ( """let r = { health = 100 }
r.health = r.health - 1
return r.health"""
                  , Just (VNumber 99)
                  )
                , ( """let r = { health = 100 }
let f = function(rec):
    rec.health = rec.health - 1
end
f(r)
return r.health"""
                  , Just (VNumber 99)
                  )

                -- can't invent a new field on an already-defined record
                , ( """let r = { x = 1 }
r.y = 2"""
                  , Nothing
                  )

                -- no auto-vivification: every step of a field chain must
                -- already exist and already be a record
                , ( """let r = { a = 1 }
r.a.b = 2"""
                  , Nothing
                  )
                ]
        , describe "run: let/assignment/scoping" <|
            List.map (testValue (I.run noNatives))
                [ ( "let x = 1\nreturn x", Just (VNumber 1) )
                , ( "let x = 1\nx = 2\nreturn x", Just (VNumber 2) )

                -- reassigning an undeclared name is an error
                , ( "x = 1", Nothing )

                -- redeclaring in the same scope is an error
                , ( "let x = 1\nlet x = 2", Nothing )

                -- shadowing in a nested scope is fine, and doesn't leak
                -- back out once that block ends
                , ( """let x = 1
if true:
    let x = 2
end
return x"""
                  , Just (VNumber 1)
                  )

                -- the while-loop accumulator pattern from the reference
                -- manual: declared before the loop, updated (not
                -- redeclared) inside it
                , ( """let count = 0
while count < 5:
    count = count + 1
end
return count"""
                  , Just (VNumber 5)
                  )
                ]
        , describe "run: functions, recursion, and closures" <|
            List.map (testValue (I.run noNatives))
                [ ( """let factorial = function(n):
    if n == 0:
        return 1
    end
    return n * factorial(n - 1)
end
return factorial(5)"""
                  , Just (VNumber 120)
                  )
                , ( """let abs = function(n):
    if n < 0:
        return -n
    end
    return n
end
return abs(-7)"""
                  , Just (VNumber 7)
                  )

                -- the counter-closure example: each call to make_counter
                -- produces an independent, privately-mutated counter
                , ( """let make_counter = function():
    let count = 0
    return function():
        count = count + 1
        return count
    end
end
let next = make_counter()
next()
next()
return next()"""
                  , Just (VNumber 3)
                  )
                , ( """let make_counter = function():
    let count = 0
    return function():
        count = count + 1
        return count
    end
end
let counter_a = make_counter()
let counter_b = make_counter()
counter_a()
counter_a()
counter_b()
return counter_a()"""
                  , Just (VNumber 3)
                  )
                ]
        , describe "run: natives" <|
            [ test "a flat native function can be called like any other" <|
                \_ ->
                    let
                        natives =
                            Dict.singleton "double" (NativeFunction doubleNative)

                        doubleNative state args =
                            case args of
                                [ VNumber n ] ->
                                    Ok ( VNumber (n * 2), state )

                                _ ->
                                    Err (I.TypeError { expected = "Number", got = VNil })
                    in
                    I.run natives "return double(21)"
                        |> Expect.equal (Ok (VNumber 42))
            , test "a native namespace is seeded as a real record, callable via Namespace.fn(...)" <|
                \_ ->
                    let
                        natives =
                            Dict.singleton "Util"
                                (NativeNamespace
                                    (Dict.singleton "double"
                                        (NativeFunction
                                            (\state args ->
                                                case args of
                                                    [ VNumber n ] ->
                                                        Ok ( VNumber (n * 2), state )

                                                    _ ->
                                                        Err (I.TypeError { expected = "Number", got = VNil })
                                            )
                                        )
                                    )
                                )
                    in
                    I.run natives "return Util.double(21)"
                        |> Expect.equal (Ok (VNumber 42))
            , test "a NativeZakExpr is parsed and evaluated once, exactly like a hand-written function" <|
                \_ ->
                    let
                        natives =
                            Dict.singleton "triple" (NativeZakExpr "function(n): return n * 3 end")
                    in
                    I.run natives "return triple(7)"
                        |> Expect.equal (Ok (VNumber 21))
            , test "a NativeZakExpr can live inside a namespace alongside plain natives, built as one record" <|
                \_ ->
                    let
                        natives =
                            Dict.singleton "Util"
                                (NativeNamespace
                                    (Dict.fromList
                                        [ ( "double", NativeFunction (\state args -> case args of
                                                [ VNumber n ] -> Ok ( VNumber (n * 2), state )
                                                _ -> Err (I.TypeError { expected = "Number", got = VNil })
                                            )
                                          )
                                        , ( "triple", NativeZakExpr "function(n): return n * 3 end" )
                                        ]
                                    )
                                )
                    in
                    I.run natives "return Util.double(3) + Util.triple(3)"
                        |> Expect.equal (Ok (VNumber 15))
            , test "true/false/nil can still be shadowed by natives... no, natives don't override them" <|
                \_ ->
                    -- natives merge in first, then true/false/nil are
                    -- inserted afterward, so a native can never accidentally
                    -- shadow one of these three
                    let
                        natives =
                            Dict.singleton "true" (NativeFunction (\state _ -> Ok ( VNumber 999, state )))
                    in
                    I.run natives "return true"
                        |> Expect.equal (Ok (VBool True))
            ]
        , describe "run: Array natives (Core v1 — length, empty?, get, set, set!, member?)" <|
            [ test "length of an empty array" <|
                \_ -> I.runExpr noNatives "Array.length([])" |> Expect.equal (Ok (VNumber 0))
            , test "length of a non-empty array" <|
                \_ -> I.runExpr noNatives "Array.length([1, 2, 3])" |> Expect.equal (Ok (VNumber 3))
            , test "length: wrong argument type" <|
                \_ ->
                    I.runExpr noNatives "Array.length(1)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "Array", got = VNumber 1 })))
            , test "length: wrong argument count" <|
                \_ ->
                    I.runExpr noNatives "Array.length([], [])"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 2 })))
            , test "empty? is true for an empty array" <|
                \_ -> I.runExpr noNatives "Array.empty?([])" |> Expect.equal (Ok (VBool True))
            , test "empty? is false for a non-empty array" <|
                \_ -> I.runExpr noNatives "Array.empty?([1])" |> Expect.equal (Ok (VBool False))
            , test "get: first, middle, and last element" <|
                \_ ->
                    Expect.all
                        [ \_ -> I.runExpr noNatives "Array.get(0, [10, 20, 30])" |> Expect.equal (Ok (VNumber 10))
                        , \_ -> I.runExpr noNatives "Array.get(1, [10, 20, 30])" |> Expect.equal (Ok (VNumber 20))
                        , \_ -> I.runExpr noNatives "Array.get(2, [10, 20, 30])" |> Expect.equal (Ok (VNumber 30))
                        ]
                        ()
            , test "get: negative index is out of bounds — no Python-style \"from the end\"" <|
                \_ ->
                    I.runExpr noNatives "Array.get(-1, [10, 20, 30])"
                        |> Expect.equal (Err (RuntimeError (IndexOutOfBounds { index = -1, length = 3 })))
            , test "get: index == length is still out of bounds" <|
                \_ ->
                    I.runExpr noNatives "Array.get(3, [10, 20, 30])"
                        |> Expect.equal (Err (RuntimeError (IndexOutOfBounds { index = 3, length = 3 })))
            , test "get: wrong first argument type" <|
                \_ ->
                    I.runExpr noNatives "Array.get(\"x\", [1])"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VString "x" })))
            , test "get: wrong second argument type" <|
                \_ ->
                    I.runExpr noNatives "Array.get(0, 1)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "Array", got = VNumber 1 })))
            , test "get: wrong argument count" <|
                \_ ->
                    I.runExpr noNatives "Array.get(0)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            , test "set is pure: the original array is untouched, a new one is returned" <|
                \_ ->
                    I.run noNatives
                        """
                        let a = [1, 2, 3]
                        let b = a
                        Array.set(0, 99, a)
                        return Array.get(0, b)
                        """
                        |> Expect.equal (Ok (VNumber 1))
            , test "set returns a new array reflecting the change" <|
                \_ ->
                    I.run noNatives
                        """
                        let a = [1, 2, 3]
                        let b = Array.set(0, 99, a)
                        return Array.get(0, b)
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "set: out of bounds is an error, same as get" <|
                \_ ->
                    I.runExpr noNatives "Array.set(3, 99, [1, 2, 3])"
                        |> Expect.equal (Err (RuntimeError (IndexOutOfBounds { index = 3, length = 3 })))
            , test "set!: mutates in place, visible through an alias — the whole point of Array having heap identity" <|
                \_ ->
                    I.run noNatives
                        """
                        let a = [1, 2, 3]
                        let b = a
                        Array.set!(0, 99, a)
                        return Array.get(0, b)
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "set! returns the array itself" <|
                \_ ->
                    I.run noNatives
                        """
                        let a = [1, 2, 3]
                        let b = Array.set!(0, 99, a)
                        return Array.get(0, b)
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "set!: out of bounds is an error, same as get/set" <|
                \_ ->
                    I.runExpr noNatives "Array.set!(-1, 99, [1, 2, 3])"
                        |> Expect.equal (Err (RuntimeError (IndexOutOfBounds { index = -1, length = 3 })))
            , test "member? is true when the value is present" <|
                \_ -> I.runExpr noNatives "Array.member?(2, [1, 2, 3])" |> Expect.equal (Ok (VBool True))
            , test "member? is false when the value is absent" <|
                \_ -> I.runExpr noNatives "Array.member?(9, [1, 2, 3])" |> Expect.equal (Ok (VBool False))
            , test "member?: wrong argument type" <|
                \_ ->
                    I.runExpr noNatives "Array.member?(1, 2)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "Array", got = VNumber 2 })))
            , test "member?: wrong argument count" <|
                \_ ->
                    I.runExpr noNatives "Array.member?(1)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            , test "== is now reference identity, not structural — two separately-built arrays with equal contents are not ==" <|
                \_ -> I.runExpr noNatives "[1, 2] == [1, 2]" |> Expect.equal (Ok (VBool False))
            , test "== is true for the same array reached through two different names" <|
                \_ ->
                    I.run noNatives "let a = [1, 2]\nlet b = a\nreturn a == b"
                        |> Expect.equal (Ok (VBool True))
            ]
        , describe "exact RuntimeError returned (not just \"some\" failure)" <|
            -- `testValue`'s Just/Nothing convention above only proves an
            -- input fails, not that it fails for the *specific* reason
            -- intended — a bug that swapped in the wrong RuntimeError
            -- variant (or even a SyntaxError) would still pass those. These
            -- pin down the exact error for each RuntimeError case.
            [ test "undefined name" <|
                \_ ->
                    I.runExpr noNatives "undefined_name"
                        |> Expect.equal (Err (RuntimeError (UndefinedName "undefined_name")))
            , test "redeclaring a name in the same scope" <|
                \_ ->
                    I.run noNatives "let x = 1\nlet x = 2"
                        |> Expect.equal (Err (RuntimeError (AlreadyDefined "x")))
            , test "assigning to an undeclared name" <|
                \_ ->
                    I.run noNatives "x = 1"
                        |> Expect.equal (Err (RuntimeError (UndefinedName "x")))
            , test "reading a field that doesn't exist" <|
                \_ ->
                    I.runExpr noNatives "{ x = 1 }.y"
                        |> Expect.equal (Err (RuntimeError (UndefinedField "y")))
            , test "inventing a new field via assignment" <|
                \_ ->
                    I.run noNatives "let r = { x = 1 }\nr.y = 2"
                        |> Expect.equal (Err (RuntimeError (UndefinedField "y")))
            , test "field access on a non-record" <|
                \_ ->
                    I.runExpr noNatives "(1).x"
                        |> Expect.equal (Err (RuntimeError (NotARecord (VNumber 1) "x")))
            , test "calling a non-function" <|
                \_ ->
                    I.runExpr noNatives "(1)(2)"
                        |> Expect.equal (Err (RuntimeError (NotAFunction (VNumber 1))))
            , test "wrong argument count" <|
                \_ ->
                    I.runExpr noNatives "function(a, b): return a end(1)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            , test "type error: adding a string to a number" <|
                \_ ->
                    I.runExpr noNatives "1 + \"a\""
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VString "a" })))
            , test "division by zero" <|
                \_ ->
                    I.runExpr noNatives "1 / 0"
                        |> Expect.equal (Err (RuntimeError (DivisionByZero "1 / 0 is undefined")))
            , test "floor-division by zero" <|
                \_ ->
                    I.runExpr noNatives "1 // 0"
                        |> Expect.equal (Err (RuntimeError (DivisionByZero "1 // 0 is undefined")))
            ]
        ]
