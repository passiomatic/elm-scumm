module Test.Zak.Math exposing (suite)

import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I exposing (Error(..), RuntimeError(..), Value(..))
import Zak.Math as Math


run : String -> Result Error Value
run =
    I.run Math.natives


{-| Compares the `Float` inside an `Ok (VNumber _)` result with a
tolerance — trig results are irrational, so (per elm-test's own warning)
this can't use exact `Expect.equal` the way the arity/type-error tests
below do.
-}
expectNumber : Float -> Result Error Value -> Expect.Expectation
expectNumber expected result =
    case result of
        Ok (VNumber actual) ->
            Expect.within (Expect.Absolute 0.000001) expected actual

        Ok other ->
            Expect.fail ("expected a number, got: " ++ Debug.toString other)

        Err err ->
            Expect.fail ("expected " ++ String.fromFloat expected ++ ", but failed: " ++ Debug.toString err)


suite : Test
suite =
    describe "Zak.Math"
        [ describe "cos" <|
            [ test "cos(0) is 1" <| \_ -> run "return cos(0)" |> expectNumber 1
            , test "cos(pi) is -1" <| \_ -> run "return cos(3.141592653589793)" |> expectNumber -1
            , test "cos(1) matches Elm's own cos" <| \_ -> run "return cos(1)" |> expectNumber (cos 1)
            , test "wrong argument count" <|
                \_ -> run "return cos(1, 2)" |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 2 })))
            , test "wrong argument type" <|
                \_ -> run "return cos(\"x\")" |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VString "x" })))
            ]
        , describe "sin" <|
            [ test "sin(0) is 0" <| \_ -> run "return sin(0)" |> expectNumber 0
            , test "sin(pi / 2) is 1" <| \_ -> run "return sin(1.5707963267948966)" |> expectNumber 1
            , test "sin(1) matches Elm's own sin" <| \_ -> run "return sin(1)" |> expectNumber (sin 1)
            , test "wrong argument count" <|
                \_ -> run "return sin()" |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 0 })))
            , test "wrong argument type" <|
                \_ -> run "return sin(true)" |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VBool True })))
            ]
        , describe "tan" <|
            [ test "tan(0) is 0" <| \_ -> run "return tan(0)" |> expectNumber 0
            , test "tan(1) matches Elm's own tan" <| \_ -> run "return tan(1)" |> expectNumber (tan 1)
            , test "wrong argument count" <|
                \_ -> run "return tan(1, 2, 3)" |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 3 })))
            , test "wrong argument type" <|
                \_ -> run "return tan(nil)" |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VNil })))
            ]
        , describe "acos" <|
            [ test "acos(1) is 0" <| \_ -> run "return acos(1)" |> expectNumber 0
            , test "acos(0) is pi / 2" <| \_ -> run "return acos(0)" |> expectNumber 1.5707963267948966
            , test "acos(0.5) matches Elm's own acos" <| \_ -> run "return acos(0.5)" |> expectNumber (acos 0.5)
            , test "wrong argument count" <|
                \_ -> run "return acos()" |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 0 })))
            , test "wrong argument type" <|
                \_ -> run "return acos(\"x\")" |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VString "x" })))
            ]
        , describe "asin" <|
            [ test "asin(0) is 0" <| \_ -> run "return asin(0)" |> expectNumber 0
            , test "asin(1) is pi / 2" <| \_ -> run "return asin(1)" |> expectNumber 1.5707963267948966
            , test "asin(0.5) matches Elm's own asin" <| \_ -> run "return asin(0.5)" |> expectNumber (asin 0.5)
            , test "wrong argument count" <|
                \_ -> run "return asin(1, 2)" |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 2 })))
            , test "wrong argument type" <|
                \_ -> run "return asin(true)" |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VBool True })))
            ]
        , describe "atan" <|
            [ test "atan(0) is 0" <| \_ -> run "return atan(0)" |> expectNumber 0
            , test "atan(1) is pi / 4" <| \_ -> run "return atan(1)" |> expectNumber 0.7853981633974483
            , test "atan(2) matches Elm's own atan" <| \_ -> run "return atan(2)" |> expectNumber (atan 2)
            , test "wrong argument count" <|
                \_ -> run "return atan()" |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 0 })))
            , test "wrong argument type" <|
                \_ -> run "return atan(nil)" |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VNil })))
            ]
        , describe "atan2" <|
            [ test "atan2(1, 1) is pi / 4" <| \_ -> run "return atan2(1, 1)" |> expectNumber 0.7853981633974483
            , test "atan2(0, 1) is 0" <| \_ -> run "return atan2(0, 1)" |> expectNumber 0
            , test "atan2(1, 0) is pi / 2" <| \_ -> run "return atan2(1, 0)" |> expectNumber 1.5707963267948966
            , test "atan2(3, 4) matches Elm's own atan2" <| \_ -> run "return atan2(3, 4)" |> expectNumber (atan2 3 4)
            , test "wrong argument count (too few)" <|
                \_ -> run "return atan2(1)" |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            , test "wrong argument count (too many)" <|
                \_ -> run "return atan2(1, 2, 3)" |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 3 })))
            , test "wrong first argument type" <|
                \_ -> run "return atan2(\"x\", 1)" |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VString "x" })))
            , test "wrong second argument type" <|
                \_ -> run "return atan2(1, \"y\")" |> Expect.equal (Err (RuntimeError (TypeError { expected = "Number", got = VString "y" })))
            ]
        ]
