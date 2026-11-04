module Test.Engine.Callback exposing (suite)

import Engine.Callback as Callback
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState exposing (logged)
import Zak exposing (LogLevel(..), Value(..), World)


{-| A world where `source` ran, its logs taken out.
-}
worldWith : String -> World ()
worldWith source =
    Zak.run source (Zak.init () [])
        |> Result.map Tuple.second
        |> Result.withDefault (Zak.init () [])
        |> Zak.takeEffects
        |> Tuple.second


{-| A number answer.
-}
number : Value -> World game -> Maybe Float
number value _ =
    case value of
        Number n ->
            Just n

        _ ->
            Nothing


suite : Test
suite =
    describe "Engine.Callback"
        [ describe "run" <|
            let
                world =
                    Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives)
                        |> DefineHelpersFixture.loadHelpers
                        |> (\loaded ->
                                Zak.run
                                    """
                                    let waits = function():
                                        Debug.log("before")
                                        Thread.wait_for(1)
                                        Debug.log("after")
                                        return nil
                                    end
                                    Game.on_waiting = waits
                                    Game.on_failing = function():
                                        return missing
                                    end
                                    let door = { enter = waits }
                                    """
                                    loaded
                                    |> Result.map Tuple.second
                                    |> Result.withDefault loaded
                           )
                        |> Zak.takeEffects
                        |> Tuple.second
            in
            [ test "what the handler logs before its first wait is in the world, and it waits as a thread of its owner" <|
                \_ ->
                    let
                        started =
                            Callback.run "scene:3" (Callback.Game "on_waiting") [] world
                    in
                    ( logged LogPrint started, Zak.hasThreads "scene:3" started, Zak.hasThreads "game" started )
                        |> Expect.equal ( [ "before" ], True, False )
            , test "a hook is a field of the table it's given" <|
                \_ ->
                    case Zak.getGlobal "door" world of
                        Just door ->
                            Callback.run "scene:3" (Callback.Hook door "enter") [] world
                                |> (\started -> ( logged LogPrint started, Zak.hasThreads "scene:3" started ))
                                |> Expect.equal ( [ "before" ], True )

                        Nothing ->
                            Expect.fail "no door"
            , test "a callback the game didn't set changes nothing" <|
                \_ ->
                    Callback.run "scene:3" (Callback.Game "on_nothing") [] world
                        |> Expect.equal world
            , test "an error before its first wait is logged" <|
                \_ ->
                    Callback.run "game" (Callback.Game "on_failing") [] world
                        |> logged LogError
                        |> List.length
                        |> Expect.equal 1
            ]
        , describe "query"
            [ test "gives back the answer, as read" <|
                \_ ->
                    worldWith "const Inventory = { items = function(n): return n * 10 end }"
                        |> Callback.query number (Callback.Inventory "items") [ Number 2 ]
                        |> Tuple.first
                        |> Expect.equal (Just 20)
            , test "reads a table the call made in the world the call left" <|
                \_ ->
                    let
                        size value world =
                            Zak.getField "size" value world |> Maybe.andThen (\field -> number field world)
                    in
                    worldWith "const Inventory = { items = function(n): return { size = n } end }"
                        |> Callback.query size (Callback.Inventory "items") [ Number 3 ]
                        |> Tuple.first
                        |> Expect.equal (Just 3)
            , test "the world comes back as it was, with what the call logged" <|
                \_ ->
                    let
                        ( _, after ) =
                            worldWith
                                """
                                let count = { n = 0 }
                                const Input = {
                                    on_hover = function(x):
                                        count.n = 1
                                        Debug.log("asked")
                                        return nil
                                    end
                                }
                                """
                                |> Callback.query number (Callback.Input "on_hover") [ Nil ]
                    in
                    ( Zak.run "return count.n" after |> Result.map Tuple.first |> Result.toMaybe, logged LogPrint after )
                        |> Expect.equal ( Just (Number 0), [ "asked" ] )
            , test "without the table or the field, it's Nothing, and nothing is logged: the game doesn't have that part" <|
                \_ ->
                    [ worldWith "const Items = {}", worldWith "const Inventory = {}" ]
                        |> List.map (Callback.query number (Callback.Inventory "items") [ Number 2 ] >> Tuple.mapSecond (logged LogError))
                        |> Expect.equal [ ( Nothing, [] ), ( Nothing, [] ) ]
            , test "a field that isn't a function is an error, logged" <|
                \_ ->
                    worldWith "const Inventory = { items = 3 }"
                        |> Callback.query number (Callback.Inventory "items") [ Number 2 ]
                        |> Tuple.mapSecond (logged LogError >> List.length)
                        |> Expect.equal ( Nothing, 1 )
            ]
        ]
