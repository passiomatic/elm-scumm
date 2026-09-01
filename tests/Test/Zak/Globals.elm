module Test.Zak.Globals exposing (suite)

import Dict
import Expect
import Test exposing (Test, describe, test)
import Zak.Globals as Globals
import Zak.Interpreter as I exposing (Error(..))
import Zak.Runtime exposing (RuntimeError(..), Value(..))


{-| The bare globals (`print`/`type`) are seeded by `Zak.Interpreter.run`
itself now, automatically — no natives need passing in here at all.
-}
run : String -> Result Error Value
run =
    I.run Dict.empty


{-| `runExpr` deliberately does *not* auto-include them (see
`Zak.Interpreter`'s own doc) — so unlike `run` above, this still has to
pass `Globals.natives` in by hand to exercise `print`/`type` here.
-}
runExpr : String -> Result Error Value
runExpr =
    I.runExpr Globals.natives


suite : Test
suite =
    describe "Zak.Globals"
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
        , describe "type (a pure classification — the only possible error is arity)" <|
            [ test "string" <| \_ -> runExpr "type(\"hi\")" |> Expect.equal (Ok (VString "string"))
            , test "number" <| \_ -> runExpr "type(1)" |> Expect.equal (Ok (VString "number"))
            , test "bool" <|
                \_ ->
                    Expect.all
                        [ \_ -> runExpr "type(true)" |> Expect.equal (Ok (VString "bool"))
                        , \_ -> runExpr "type(false)" |> Expect.equal (Ok (VString "bool"))
                        ]
                        ()
            , test "nil" <| \_ -> runExpr "type(nil)" |> Expect.equal (Ok (VString "nil"))
            , test "array" <| \_ -> runExpr "type([1, 2, 3])" |> Expect.equal (Ok (VString "array"))
            , test "record — not \"table\", Zak's own name for the concept, not Lua/Squirrel's" <|
                \_ -> runExpr "type({ x = 1 })" |> Expect.equal (Ok (VString "record"))
            , test "function" <|
                \_ -> runExpr "type(function(): end)" |> Expect.equal (Ok (VString "function"))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "type(1, 2)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 1, got = 2 })))
            , test "the motivating case: branching on a value's type" <|
                \_ ->
                    run
                        """
                        let value = "hhh"
                        if type(value) == "string":
                            return 1
                        end
                        if type(value) == "number":
                            return 2
                        end
                        return 3
                        """
                        |> Expect.equal (Ok (VNumber 1))
            , test "a script can still shadow type itself with its own let, same as any other global" <|
                \_ ->
                    run "let type = function(v): return 999 end\nreturn type(1)"
                        |> Expect.equal (Ok (VNumber 999))
            ]
        ]
