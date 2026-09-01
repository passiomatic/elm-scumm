module Test.Zak.String exposing (suite)

import Dict
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I exposing (Error(..))
import Zak.Runtime exposing (RuntimeError(..), Value(..))
import Zak.String as ZakString


{-| `String` is seeded by `Zak.Interpreter.run` itself now, automatically
— no natives need passing in here at all.
-}
run : String -> Result Error Value
run =
    I.run Dict.empty


{-| `runExpr` deliberately does *not* auto-include `String` (see
`Zak.Interpreter`'s own doc) — so unlike `run` above, this still has to
pass `ZakString.natives` in by hand to exercise `String.from` here.
-}
runExpr : String -> Result Error Value
runExpr =
    I.runExpr ZakString.natives


suite : Test
suite =
    describe "Zak.String"
        [ describe "from (accepts any value — the only possible error is arity)" <|
            [ test "a string comes back unquoted, unchanged" <|
                \_ -> runExpr "String.from(\"hi\")" |> Expect.equal (Ok (VString "hi"))
            , test "a whole number prints without a trailing .0" <|
                \_ -> runExpr "String.from(99)" |> Expect.equal (Ok (VString "99"))
            , test "a fractional number" <|
                \_ -> runExpr "String.from(3.14)" |> Expect.equal (Ok (VString "3.14"))
            , test "a negative number" <|
                \_ -> runExpr "String.from(-3)" |> Expect.equal (Ok (VString "-3"))
            , test "true/false" <|
                \_ ->
                    Expect.all
                        [ \_ -> runExpr "String.from(true)" |> Expect.equal (Ok (VString "true"))
                        , \_ -> runExpr "String.from(false)" |> Expect.equal (Ok (VString "false"))
                        ]
                        ()
            , test "nil" <|
                \_ -> runExpr "String.from(nil)" |> Expect.equal (Ok (VString "nil"))
            , test "an array gets a fixed placeholder, not a recursive rendering" <|
                \_ -> runExpr "String.from([1, 2, 3])" |> Expect.equal (Ok (VString "<array>"))
            , test "a record gets a fixed placeholder" <|
                \_ -> runExpr "String.from({ x = 1 })" |> Expect.equal (Ok (VString "<record>"))
            , test "a function gets a fixed placeholder" <|
                \_ -> runExpr "String.from(function(): end)" |> Expect.equal (Ok (VString "<function>"))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "String.from(1, 2)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 2 })))
            , test "the motivating case: building a message with ++" <|
                \_ ->
                    run "let shots = 99\nreturn \"I have \" ++ String.from(shots) ++ \" shots left\""
                        |> Expect.equal (Ok (VString "I have 99 shots left"))
            ]
        , test "a script can still shadow String itself with its own let, same as any other global" <|
            \_ ->
                run "let String = { from = function(v): return 999 end }\nreturn String.from(1)"
                    |> Expect.equal (Ok (VNumber 999))
        ]
