module Test.Zak.Stdlib exposing (suite)

import Dict
import Expect
import Test exposing (Test, describe, test)
import Zak.Interpreter as I exposing (NativeValue(..), Value(..))
import Zak.Stdlib as Stdlib


suite : Test
suite =
    describe "Zak.Stdlib"
        [ test "Math is available with zero caller-supplied natives" <|
            \_ ->
                Stdlib.run Dict.empty "return Math.abs(-5)"
                    |> Expect.equal (Ok (VNumber 5))
        , test "Array is available with zero caller-supplied natives (Zak.Interpreter's own guarantee, not this module's — see Test.Zak.Interpreter for that directly)" <|
            \_ ->
                Stdlib.run Dict.empty "return Array.length([1, 2, 3])"
                    |> Expect.equal (Ok (VNumber 3))
        , test "Record is available with zero caller-supplied natives (same: Zak.Interpreter's own guarantee)" <|
            \_ ->
                Stdlib.run Dict.empty "return Record.get(\"x\", { x = 1 })"
                    |> Expect.equal (Ok (VNumber 1))
        , test "print is available with zero caller-supplied natives" <|
            \_ ->
                Stdlib.run Dict.empty "return print(\"hi\")"
                    |> Expect.equal (Ok VNil)
        , test "type is available with zero caller-supplied natives" <|
            \_ ->
                Stdlib.run Dict.empty "return type(1)"
                    |> Expect.equal (Ok (VString "number"))
        , test "String is available with zero caller-supplied natives" <|
            \_ ->
                Stdlib.run Dict.empty "return String.from(99)"
                    |> Expect.equal (Ok (VString "99"))
        , test "a caller's own native coexists alongside the stdlib" <|
            \_ ->
                let
                    gameNatives =
                        Dict.singleton "walk_to" (NativeFunction (\state _ -> Ok ( VNil, state )))
                in
                Stdlib.run gameNatives "walk_to()\nreturn Math.abs(-5) + Array.length([1, 2])"
                    |> Expect.equal (Ok (VNumber 7))
        , test "a caller cannot override Math — the stdlib name always wins" <|
            \_ ->
                let
                    gameNatives =
                        Dict.singleton "Math" (NativeFunction (\state _ -> Ok ( VNumber 999, state )))
                in
                Stdlib.run gameNatives "return Math.abs(-5)"
                    |> Expect.equal (Ok (VNumber 5))
        , test "a caller cannot override Array — Zak.Interpreter's builtinNatives always wins (this module has no say in it)" <|
            \_ ->
                let
                    gameNatives =
                        Dict.singleton "Array" (NativeFunction (\state _ -> Ok ( VNumber 999, state )))
                in
                Stdlib.run gameNatives "return Array.length([1, 2, 3])"
                    |> Expect.equal (Ok (VNumber 3))
        , test "a caller cannot override Record — same, Zak.Interpreter's own protection" <|
            \_ ->
                let
                    gameNatives =
                        Dict.singleton "Record" (NativeFunction (\state _ -> Ok ( VNumber 999, state )))
                in
                Stdlib.run gameNatives "return Record.get(\"x\", { x = 1 })"
                    |> Expect.equal (Ok (VNumber 1))
        , test "a caller cannot override print — the stdlib name always wins" <|
            \_ ->
                let
                    gameNatives =
                        Dict.singleton "print" (NativeFunction (\state _ -> Ok ( VNumber 999, state )))
                in
                Stdlib.run gameNatives "return print(\"hi\")"
                    |> Expect.equal (Ok VNil)
        , test "a caller cannot override type — the stdlib name always wins" <|
            \_ ->
                let
                    gameNatives =
                        Dict.singleton "type" (NativeFunction (\state _ -> Ok ( VNumber 999, state )))
                in
                Stdlib.run gameNatives "return type(1)"
                    |> Expect.equal (Ok (VString "number"))
        , test "a caller cannot override String — the stdlib name always wins" <|
            \_ ->
                let
                    gameNatives =
                        Dict.singleton "String" (NativeFunction (\state _ -> Ok ( VNumber 999, state )))
                in
                Stdlib.run gameNatives "return String.from(99)"
                    |> Expect.equal (Ok (VString "99"))
        , test "runExpr also carries the stdlib guarantee" <|
            \_ ->
                Stdlib.runExpr Dict.empty "Math.pi > 3"
                    |> Expect.equal (Ok (VBool True))
        ]
