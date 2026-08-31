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
        , test "Array is available with zero caller-supplied natives" <|
            \_ ->
                Stdlib.run Dict.empty "return Array.length([1, 2, 3])"
                    |> Expect.equal (Ok (VNumber 3))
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
        , test "a caller cannot override Array — the stdlib name always wins" <|
            \_ ->
                let
                    gameNatives =
                        Dict.singleton "Array" (NativeFunction (\state _ -> Ok ( VNumber 999, state )))
                in
                Stdlib.run gameNatives "return Array.length([1, 2, 3])"
                    |> Expect.equal (Ok (VNumber 3))
        , test "runExpr also carries the stdlib guarantee" <|
            \_ ->
                Stdlib.runExpr Dict.empty "Math.pi > 3"
                    |> Expect.equal (Ok (VBool True))
        ]
