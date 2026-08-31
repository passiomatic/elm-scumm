module Test.Zak.Print exposing (suite)

import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I exposing (Error(..), RuntimeError(..), Value(..))
import Zak.Print as Print


run : String -> Result Error Value
run =
    I.run Print.natives


suite : Test
suite =
    describe "Zak.Print"
        [ describe "print" <|
            [ test "printing a string returns nil" <|
                \_ -> run "return print(\"Hi there!\")" |> Expect.equal (Ok VNil)
            , test "wrong argument type" <|
                \_ ->
                    run "return print(1)"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "String", got = VNumber 1 })))
            , test "wrong argument count" <|
                \_ ->
                    run "return print(\"a\", \"b\")"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 2 })))
            , test "a script can still shadow print itself with its own let, same as any other global" <|
                \_ ->
                    run "let print = function(s): return 999 end\nreturn print(\"hi\")"
                        |> Expect.equal (Ok (VNumber 999))
            ]
        ]
