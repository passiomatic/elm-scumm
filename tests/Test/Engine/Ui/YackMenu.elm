module Test.Engine.Ui.YackMenu exposing (suite)

import Engine
import Engine.Ui.YackMenu as YackMenu
import Expect
import Test exposing (Test, describe, test)
import Zak exposing (Value(..), World)


{-| A world whose runner shows `["Hi.", "Bye."]`, as a conversation's
thread, or not.
-}
world : Bool -> World
world running =
    let
        showing =
            Zak.run "let _yack_chosen = nil\nlet _yack_choices = [\"Hi.\", \"Bye.\"]\nlet runner = function(): Thread.wait_for(1) end" (Zak.init [])
                |> Result.map Tuple.second
                |> Result.withDefault (Zak.init [])
    in
    if running then
        Zak.getGlobal "runner" showing
            |> Maybe.andThen (\runner -> Zak.startThread Engine.yackThreadsOwner runner [] showing |> Result.toMaybe)
            |> Maybe.map Tuple.second
            |> Maybe.withDefault showing

    else
        showing


suite : Test
suite =
    describe "Engine.Ui.YackMenu"
        [ test "the choices the runner shows, in order" <|
            \_ ->
                YackMenu.choices (world True)
                    |> Expect.equal [ "Hi.", "Bye." ]
        , test "no menu when no conversation is running, as after its runner failed" <|
            \_ ->
                YackMenu.choices (world False)
                    |> Expect.equal []
        , test "choosing sets the picked choice's number, counting from 1" <|
            \_ ->
                List.map (\number -> YackMenu.choose number (world True) |> Zak.getGlobal "_yack_chosen") [ 2, 0, 3 ]
                    |> Expect.equal [ Just (Number 2), Just Nil, Just Nil ]
        ]
