module Test.Engine.Natives.Thread exposing (suite)

import Engine
import Engine.Actor as Actor
import Engine.Game as Game exposing (Game)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Natives.Thread as ThreadNatives
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Zak exposing (Value(..), World)


{-| A world with the engine's natives and the helpers `Delores/` defines,
from `DefineHelpersFixture`.
-}
worldWithDefineHelpers : World Game
worldWithDefineHelpers =
    Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ ThreadNatives.natives)
        |> DefineHelpersFixture.loadHelpers


suite : Test
suite =
    describe "Thread.with_input_off(body)" <|
        [ test "the caller waits for the body; input is off while the body runs, and back on when it ends" <|
            \_ ->
                inputOffSteps [ 1, 0 ]
                    """
                    Thread.with_input_off(function():
                        log.value = "body"
                        Thread.wait_for(1)
                        log.value = "body done"
                    end)
                    log.value = "after"
                    """
                    |> Expect.equal [ ( True, "body" ), ( False, "body done" ), ( False, "after" ) ]
        , test "the body runs as a thread of the input-off owner, not the caller's" <|
            \_ ->
                let
                    started =
                        Engine.startGlobalThread callerOwner "caller" [] (inputOffWorld "Thread.with_input_off(function(): Thread.wait_for(1) end)")
                in
                ( Zak.hasThreads Game.inputOffThreadsOwner started, Zak.threadCount started )
                    |> Expect.equal ( True, 2 )
        , test "a body that never waits never turns input off, and the caller carries on" <|
            \_ ->
                inputOffSteps [ 0 ] "Thread.with_input_off(function(): log.value = \"body done\" end)\nlog.value = \"after\""
                    |> Expect.equal [ ( False, "body done" ), ( False, "after" ) ]
        , test "nested blocks don't wait for each other: input stays off until the outer one ends" <|
            \_ ->
                inputOffSteps [ 1, 0, 0 ]
                    """
                    log.value = "start"
                    Thread.with_input_off(function():
                        Thread.with_input_off(function():
                            Thread.wait_for(1)
                            log.value = "inner done"
                        end)
                        log.value = "outer done"
                    end)
                    log.value = "after"
                    """
                    |> Expect.equal [ ( True, "start" ), ( True, "inner done" ), ( False, "outer done" ), ( False, "after" ) ]
        , test "a body that fails after a wait turns input back on, and the caller carries on" <|
            \_ ->
                inputOffSteps [ 1, 0 ]
                    """
                    Thread.with_input_off(function():
                        log.value = "body"
                        Thread.wait_for(1)
                        return missing
                    end)
                    log.value = "after"
                    """
                    |> Expect.equal [ ( True, "body" ), ( False, "body" ), ( False, "after" ) ]
        , test "the threads the body starts keep input off, after the caller has carried on" <|
            \_ ->
                inputOffSteps [ 0, 1, 1 ]
                    """
                    Thread.with_input_off(function():
                        Thread.start(function(): Thread.wait_for(2) end)
                    end)
                    log.value = "after"
                    """
                    |> Expect.equal [ ( True, "" ), ( True, "after" ), ( True, "after" ), ( False, "after" ) ]
        , test "Game.is_input_off() is true while the body runs, and false once it ends" <|
            \_ ->
                inputOffSteps [ 1, 0 ]
                    """
                    Thread.with_input_off(function():
                        if Game.is_input_off():
                            log.value = "off inside"
                        end
                        Thread.wait_for(1)
                    end)
                    if not Game.is_input_off():
                        log.value = "on after"
                    end
                    """
                    |> Expect.equal [ ( True, "off inside" ), ( False, "off inside" ), ( False, "on after" ) ]
        , test "the input is InputOff while the body runs, and InputOn once it ends" <|
            \_ ->
                let
                    started =
                        Engine.startGlobalThread callerOwner "caller" [] (inputOffWorld "Thread.with_input_off(function(): Thread.wait_for(1) end)")
                in
                ( Game.input started, Game.input (Zak.tick 1 started |> Tuple.second) )
                    |> Expect.equal ( Game.InputOff, Game.InputOn )
        , test "outside a thread it's an error: the caller has to wait" <|
            \_ ->
                Zak.run "Thread.with_input_off(function(): return nil end)" (inputOffWorld "return nil")
                    |> Expect.err
        ]


{-| The owner the tests' `caller` runs under: an actor's action, as a
verb does.
-}
callerOwner : String
callerOwner =
    Actor.actionThreadsOwner 1000


{-| `worldWithDefineHelpers` (so `Thread.with_input_off` too), with a
`log` table and a global `caller` whose body is `callerBody` (any
indentation: it's re-indented to fit).
-}
inputOffWorld : String -> World Game
inputOffWorld callerBody =
    let
        source =
            "let log = { value = \"\" }\nlet caller = function():\n" ++ reindent callerBody ++ "\n    return nil\nend"

        reindent body =
            let
                bodyLines =
                    String.lines body |> List.filter (\line -> String.trim line /= "")

                margin =
                    bodyLines
                        |> List.map (\line -> String.length line - String.length (String.trimLeft line))
                        |> List.minimum
                        |> Maybe.withDefault 0
            in
            bodyLines |> List.map (\line -> "    " ++ String.dropLeft margin line) |> String.join "\n"
    in
    case Zak.run source (Tuple.second (Zak.takeEffects worldWithDefineHelpers)) of
        Ok ( _, world ) ->
            Tuple.second (Zak.takeEffects world)

        Err error ->
            Debug.todo ("test script failed to run: " ++ Zak.errorToString "" error ++ "\n" ++ source)


{-| Starts `caller` as a thread, as the engine starts a verb, then ticks
by each of `dts`: whether input is off and `log.value`, right after the
start and after each tick.
-}
inputOffSteps : List Float -> String -> List ( Bool, String )
inputOffSteps dts callerBody =
    let
        started =
            Engine.startGlobalThread callerOwner "caller" [] (inputOffWorld callerBody)

        step world =
            ( Zak.hasThreads Game.inputOffThreadsOwner world
            , case Zak.getGlobal "log" world |> Maybe.andThen (\log -> Zak.getField "value" log world) of
                Just (String value) ->
                    value

                _ ->
                    "?"
            )
    in
    List.foldl
        (\dt ( steps, world ) ->
            let
                ( _, next ) =
                    Zak.tick dt world
            in
            ( steps ++ [ step next ], next )
        )
        ( [ step started ], started )
        dts
        |> Tuple.first
