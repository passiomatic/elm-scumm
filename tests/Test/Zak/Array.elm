module Test.Zak.Array exposing (suite)

import Expect
import Test exposing (Test, describe, test)
import Zak.Array as Array
import Zak.Interpreter as I exposing (Error(..), RuntimeError(..), Value(..))


run : String -> Result Error Value
run =
    I.run Array.natives


runExpr : String -> Result Error Value
runExpr =
    I.runExpr Array.natives


suite : Test
suite =
    describe "Zak.Array (Core v1 — length, empty?, get, set, set!, member?)"
        [ describe "length" <|
            [ test "of an empty array" <|
                \_ -> runExpr "Array.length([])" |> Expect.equal (Ok (VNumber 0))
            , test "of a non-empty array" <|
                \_ -> runExpr "Array.length([1, 2, 3])" |> Expect.equal (Ok (VNumber 3))
            , test "wrong argument type" <|
                \_ ->
                    runExpr "Array.length(1)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "Array", got = VNumber 1 })))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "Array.length([], [])"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 2 })))
            ]
        , describe "empty?" <|
            [ test "true for an empty array" <|
                \_ -> runExpr "Array.empty?([])" |> Expect.equal (Ok (VBool True))
            , test "false for a non-empty array" <|
                \_ -> runExpr "Array.empty?([1])" |> Expect.equal (Ok (VBool False))
            , test "wrong argument type" <|
                \_ ->
                    runExpr "Array.empty?(1)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "Array", got = VNumber 1 })))
            ]
        , describe "get" <|
            [ test "first, middle, and last element" <|
                \_ ->
                    Expect.all
                        [ \_ -> runExpr "Array.get(0, [10, 20, 30])" |> Expect.equal (Ok (VNumber 10))
                        , \_ -> runExpr "Array.get(1, [10, 20, 30])" |> Expect.equal (Ok (VNumber 20))
                        , \_ -> runExpr "Array.get(2, [10, 20, 30])" |> Expect.equal (Ok (VNumber 30))
                        ]
                        ()
            , test "negative index is out of bounds — no Python-style \"from the end\"" <|
                \_ ->
                    runExpr "Array.get(-1, [10, 20, 30])"
                        |> Expect.equal (Err (RuntimeError (IndexOutOfBounds { index = -1, length = 3 })))
            , test "index == length is still out of bounds" <|
                \_ ->
                    runExpr "Array.get(3, [10, 20, 30])"
                        |> Expect.equal (Err (RuntimeError (IndexOutOfBounds { index = 3, length = 3 })))
            , test "wrong first argument type" <|
                \_ ->
                    runExpr "Array.get(\"x\", [1])"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VString "x" })))
            , test "wrong second argument type" <|
                \_ ->
                    runExpr "Array.get(0, 1)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "Array", got = VNumber 1 })))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "Array.get(0)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            ]
        , describe "set (pure)" <|
            [ test "the original array is untouched, a new one is returned" <|
                \_ ->
                    run
                        """
                        let a = [1, 2, 3]
                        let b = a
                        Array.set(0, 99, a)
                        return Array.get(0, b)
                        """
                        |> Expect.equal (Ok (VNumber 1))
            , test "returns a new array reflecting the change" <|
                \_ ->
                    run
                        """
                        let a = [1, 2, 3]
                        let b = Array.set(0, 99, a)
                        return Array.get(0, b)
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "out of bounds is an error, same as get" <|
                \_ ->
                    runExpr "Array.set(3, 99, [1, 2, 3])"
                        |> Expect.equal (Err (RuntimeError (IndexOutOfBounds { index = 3, length = 3 })))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "Array.set(0, 99)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 3, got = 2 })))
            ]
        , describe "set! (mutating, in place)" <|
            [ test "mutates in place, visible through an alias — the whole point of Array having heap identity" <|
                \_ ->
                    run
                        """
                        let a = [1, 2, 3]
                        let b = a
                        Array.set!(0, 99, a)
                        return Array.get(0, b)
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "returns the array itself" <|
                \_ ->
                    run
                        """
                        let a = [1, 2, 3]
                        let b = Array.set!(0, 99, a)
                        return Array.get(0, b)
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "out of bounds is an error, same as get/set" <|
                \_ ->
                    runExpr "Array.set!(-1, 99, [1, 2, 3])"
                        |> Expect.equal (Err (RuntimeError (IndexOutOfBounds { index = -1, length = 3 })))
            ]
        , describe "member?" <|
            [ test "true when the value is present" <|
                \_ -> runExpr "Array.member?(2, [1, 2, 3])" |> Expect.equal (Ok (VBool True))
            , test "false when the value is absent" <|
                \_ -> runExpr "Array.member?(9, [1, 2, 3])" |> Expect.equal (Ok (VBool False))
            , test "wrong argument type" <|
                \_ ->
                    runExpr "Array.member?(1, 2)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "Array", got = VNumber 2 })))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "Array.member?(1)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            ]
        , test "a script can still shadow Array itself with its own let, same as any other global" <|
            \_ ->
                run "let Array = { length = function(a): return 999 end }\nreturn Array.length([1, 2, 3])"
                    |> Expect.equal (Ok (VNumber 999))
        ]
