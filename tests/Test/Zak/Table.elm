module Test.Zak.Table exposing (suite)

import Dict
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I exposing (Error(..))
import Zak.Runtime exposing (RuntimeError(..), Value(..))


{-| `Table` is seeded by `Zak.Interpreter` itself (see that module's own
doc), same as `Array` — no natives need passing in here at all.
-}
run : String -> Result Error Value
run =
    I.run Dict.empty


runExpr : String -> Result Error Value
runExpr =
    I.runExpr Dict.empty


suite : Test
suite =
    describe "Zak.Table (get, get_default, set, member?)"
        [ describe "get" <|
            [ test "reads an existing field" <|
                \_ -> runExpr "Table.get(\"x\", { x = 1 })" |> Expect.equal (Ok (VNumber 1))
            , test "missing field is a hard error, same as dot access" <|
                \_ ->
                    runExpr "Table.get(\"y\", { x = 1 })"
                        |> Expect.equal (Err (RuntimeError (UndefinedField "y")))
            , test "wrong first argument type" <|
                \_ ->
                    runExpr "Table.get(1, { x = 1 })"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "String", got = VNumber 1 })))
            , test "wrong second argument type" <|
                \_ ->
                    runExpr "Table.get(\"x\", 1)"
                        |> Expect.equal (Err (RuntimeError (NotATable (VNumber 1) "x")))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "Table.get(\"x\")"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            ]
        , describe "set (mutating, in place — creates the field if it doesn't already exist)" <|
            [ test "mutates in place, visible through an alias — the whole point of Table having heap identity" <|
                \_ ->
                    run
                        """
                        let r = { x = 1 }
                        let s = r
                        Table.set("x", 99, r)
                        return Table.get("x", s)
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "returns the table itself" <|
                \_ ->
                    run
                        """
                        let r = { x = 1 }
                        let s = Table.set("x", 99, r)
                        return Table.get("x", s)
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "creates the field if it doesn't already exist, same as table.field = value" <|
                \_ ->
                    run
                        """
                        let r = {}
                        Table.set("x", 99, r)
                        return Table.get("x", r)
                        """
                        |> Expect.equal (Ok (VNumber 99))
            , test "wrong first argument type" <|
                \_ ->
                    runExpr "Table.set(1, 99, { x = 1 })"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "String", got = VNumber 1 })))
            , test "wrong third argument type" <|
                \_ ->
                    runExpr "Table.set(\"x\", 99, 1)"
                        |> Expect.equal (Err (RuntimeError (NotATable (VNumber 1) "x")))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "Table.set(\"x\", 99)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 3, got = 2 })))
            ]
        , describe "get_default (like get, but a missing field returns the default instead of erroring)" <|
            [ test "reads an existing field, ignoring the default" <|
                \_ -> runExpr "Table.get_default(\"x\", 0, { x = 1 })" |> Expect.equal (Ok (VNumber 1))
            , test "missing field returns the default instead of erroring" <|
                \_ -> runExpr "Table.get_default(\"y\", 0, { x = 1 })" |> Expect.equal (Ok (VNumber 0))
            , test "default can be any type, independent of the field's own type" <|
                \_ -> runExpr "Table.get_default(\"y\", \"none\", { x = 1 })" |> Expect.equal (Ok (VString "none"))
            , test "wrong first argument type" <|
                \_ ->
                    runExpr "Table.get_default(1, 0, { x = 1 })"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "String", got = VNumber 1 })))
            , test "wrong third argument type is still a hard error — only a missing field is softened" <|
                \_ ->
                    runExpr "Table.get_default(\"x\", 0, 1)"
                        |> Expect.equal (Err (RuntimeError (NotATable (VNumber 1) "x")))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "Table.get_default(\"x\", 0)"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 3, got = 2 })))
            ]
        , describe "member? (the only way to test for a field's presence without risking the hard error get/dot access raise)" <|
            [ test "true when the field exists" <|
                \_ -> runExpr "Table.member?(\"x\", { x = 1 })" |> Expect.equal (Ok (VBool True))
            , test "false when the field is absent" <|
                \_ -> runExpr "Table.member?(\"y\", { x = 1 })" |> Expect.equal (Ok (VBool False))
            , test "wrong first argument type" <|
                \_ ->
                    runExpr "Table.member?(1, { x = 1 })"
                        |> Expect.equal (Err (RuntimeError (TypeError { expected = "String", got = VNumber 1 })))
            , test "wrong second argument type" <|
                \_ ->
                    runExpr "Table.member?(\"x\", 1)"
                        |> Expect.equal (Err (RuntimeError (NotATable (VNumber 1) "x")))
            , test "wrong argument count" <|
                \_ ->
                    runExpr "Table.member?(\"x\")"
                        |> Expect.equal (Err (RuntimeError (WrongArgCount { expected = 2, got = 1 })))
            ]
        , test "a script can still shadow Table itself with its own let, same as any other global" <|
            \_ ->
                run "let Table = { get = function(name, r): return 999 end }\nreturn Table.get(\"x\", { x = 1 })"
                    |> Expect.equal (Ok (VNumber 999))
        ]
