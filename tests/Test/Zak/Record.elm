module Test.Zak.Record exposing (suite)

import Dict
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I exposing (Error(..), RuntimeError(..), Value(..))


{-| `Record` is seeded by `Zak.Interpreter` itself now (see that module's
own doc), so no natives need passing in here at all — kept as a named
helper anyway, matching every other suite's convention.
-}
run : String -> Result Error Value
run =
    I.run Dict.empty


runExpr : String -> Result Error Value
runExpr =
    I.runExpr Dict.empty


suite : Test
suite =
    describe "Zak.Record (get, set)"
        [ describe "get" <|
            [ test "reads an existing field, same as dot access" <|
                \_ -> runExpr "Record.get(\"x\", { x = 1 })" |> Expect.equal (Ok (VNumber 1))
            , test "missing field is an error, same as dot access" <|
                \_ ->
                    runExpr "Record.get(\"y\", { x = 1 })"
                        |> Expect.equal (Err (RuntimeError (UndefinedField "y")))
            , test "wrong first argument type" <|
                \_ ->
                    runExpr "Record.get(1, { x = 1 })"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "String", got = VNumber 1 })))
            , test "wrong second argument type — same NotARecord error dot access gives, since they share an implementation" <|
                \_ ->
                    runExpr "Record.get(\"x\", 1)"
                        |> Expect.equal (Err (RuntimeError (NotARecord (VNumber 1) "x")))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "Record.get(\"x\")"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            ]
        , describe "set (mutating, in place — creates the field if missing, same as dot assignment)" <|
            [ test "updates an existing field, mutating in place, visible through an alias" <|
                \_ ->
                    run
                        """
                        let r = { x = 1 }
                        let s = r
                        Record.set("x", 99, r)
                        return s.x
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "creates a field that doesn't exist yet, same as r.field = value" <|
                \_ ->
                    run
                        """
                        let r = { x = 1 }
                        Record.set("y", 2, r)
                        return r.y
                        """
                        |> Expect.equal (Ok (VNumber 2))
            , test "returns the record itself" <|
                \_ ->
                    run
                        """
                        let r = { x = 1 }
                        let s = Record.set("x", 99, r)
                        return s.x
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "wrong first argument type" <|
                \_ ->
                    runExpr "Record.set(1, 2, { x = 1 })"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "String", got = VNumber 1 })))
            , test "wrong third argument type — same NotARecord error dot assignment gives, since they share an implementation" <|
                \_ ->
                    runExpr "Record.set(\"x\", 2, 1)"
                        |> Expect.equal (Err (RuntimeError (NotARecord (VNumber 1) "x")))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "Record.set(\"x\", 2)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 3, got = 2 })))
            ]
        , test "a script can still shadow Record itself with its own let, same as any other global" <|
            \_ ->
                run "let Record = { get = function(name, r): return 999 end }\nreturn Record.get(\"x\", { x = 1 })"
                    |> Expect.equal (Ok (VNumber 999))
        ]
