module Test.Engine.Natives.Cutscene exposing (suite)

import Engine.Actor as Actor
import Engine.Cutscene as Cutscene
import Engine.Game as Game exposing (Game)
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Cutscene as CutsceneNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Scene as SceneNatives
import Engine.Natives.Thread as ThreadNatives
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.Calls as Calls
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Test.Engine.GameState as GameState
import Zak exposing (Problem(..), Value(..), World)


suite : Test
suite =
    describe "Cutscene"
        [ describe "Cutscene.run(body)"
            [ test "the caller waits for the body; the input is Cutscene while it runs, and back on when it ends" <|
                \_ ->
                    steps [ Tick 1, Tick 0 ]
                        """
                        Cutscene.run(function():
                            log.value = "body"
                            Thread.wait_for(1)
                            log.value = "body done"
                        end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( "cutscene", "body" ), ( "cutscene", "body done" ), ( "on", "after" ) ]
            , test "no save is taken while it runs (Engine.Game.canSave)" <|
                \_ ->
                    Calls.startGlobal callerOwner "caller" [] (cutsceneWorld "Cutscene.run(function(): Thread.wait_for(1) end)")
                        |> Game.canSave
                        |> Expect.equal False
            , test "the body runs as a thread of the cutscene owner, not the caller's" <|
                \_ ->
                    let
                        started =
                            Calls.startGlobal callerOwner "caller" [] (cutsceneWorld "Cutscene.run(function(): Thread.wait_for(1) end)")
                    in
                    ( Zak.hasThreads Cutscene.cutsceneThreadsOwner started, Zak.threadCount started )
                        |> Expect.equal ( True, 2 )
            , test "a body that never waits ends the cutscene on the next frame" <|
                \_ ->
                    steps [ Tick 0 ] "Cutscene.run(function(): log.value = \"body\" end)\nlog.value = \"after\""
                        |> Expect.equal [ ( "cutscene", "body" ), ( "on", "after" ) ]
            , test "ending it stops the threads the body started" <|
                \_ ->
                    steps [ Tick 1, Tick 0, Tick 10 ]
                        """
                        Cutscene.run(function():
                            Thread.start(function():
                                Thread.wait_for(5)
                                log.value = "leftover"
                            end)
                            Thread.wait_for(1)
                        end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( "cutscene", "" ), ( "cutscene", "" ), ( "on", "after" ), ( "on", "after" ) ]
            , test "a body that fails after a wait ends it, and the caller carries on" <|
                \_ ->
                    steps [ Tick 1, Tick 0 ]
                        """
                        Cutscene.run(function():
                            log.value = "body"
                            Thread.wait_for(1)
                            return missing
                        end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( "cutscene", "body" ), ( "cutscene", "body" ), ( "on", "after" ) ]
            , test "Cutscene.is_running() and Game.is_input_off() are true from the body's first line, and false once it ends" <|
                \_ ->
                    steps [ Tick 0 ]
                        """
                        Cutscene.run(function():
                            if Cutscene.is_running() and Game.is_input_off():
                                log.value = "running"
                            end
                        end)
                        if not Cutscene.is_running() and not Game.is_input_off():
                            log.value = "over"
                        end
                        """
                        |> Expect.equal [ ( "cutscene", "running" ), ( "on", "over" ) ]
            , test "a Thread.with_input_off block inside it leaves the input Cutscene" <|
                \_ ->
                    steps [ Tick 1, Tick 0, Tick 0 ]
                        """
                        Cutscene.run(function():
                            Thread.with_input_off(function(): Thread.wait_for(1) end)
                        end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( "cutscene", "" ), ( "cutscene", "" ), ( "cutscene", "" ), ( "on", "after" ) ]
            , test "a second one while one runs is an error" <|
                \_ ->
                    steps [ Tick 1, Tick 1 ]
                        """
                        Thread.start(function(): Cutscene.run(function(): Thread.wait_for(5) end) end)
                        Thread.wait_for(1)
                        Cutscene.run(function(): log.value = "second" end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( "cutscene", "" ), ( "cutscene", "" ), ( "cutscene", "" ) ]
            , test "an on_skip that isn't a function is an error" <|
                \_ ->
                    steps [] "Cutscene.run(function(): Thread.wait_for(1) end, 1)\nlog.value = \"after\""
                        |> Expect.equal [ ( "on", "" ) ]
            , test "outside a thread it's an error: the caller has to wait" <|
                \_ ->
                    Zak.run "Cutscene.run(function(): return nil end)" (cutsceneWorld "return nil")
                        |> Expect.err
            ]
        , describe "Cutscene.set_skippable(skippable)"
            [ test "ESC skips a cutscene by default" <|
                \_ ->
                    steps [ Escape, Tick 1, Tick 0 ] skippable
                        |> Expect.equal [ ( "cutscene", "body" ), ( "cutscene", "skipped" ), ( "cutscene", "cleanup done" ), ( "on", "after" ) ]
            , test "false on the body's first line: ESC does nothing, Cutscene.skip() still runs on_skip" <|
                \_ ->
                    let
                        unskippable =
                            """
                            Cutscene.run(function():
                                Cutscene.set_skippable(false)
                                log.value = "body"
                                Thread.wait_for(5)
                                log.value = "not skipped"
                            end, function():
                                log.value = "skipped"
                            end)
                            """
                    in
                    ( steps [ Escape ] unskippable, steps [ Skip ] unskippable )
                        |> Expect.equal
                            ( [ ( "cutscene", "body" ), ( "cutscene", "body" ) ]
                            , [ ( "cutscene", "body" ), ( "cutscene", "skipped" ) ]
                            )
            , test "false partway through: ESC skips before, not after" <|
                \_ ->
                    let
                        partway =
                            """
                            Cutscene.run(function():
                                log.value = "skippable"
                                Thread.wait_for(1)
                                Cutscene.set_skippable(false)
                                log.value = "unskippable"
                                Thread.wait_for(5)
                            end, function():
                                log.value = "skipped"
                            end)
                            """
                    in
                    ( steps [ Escape ] partway, steps [ Tick 1, Escape ] partway )
                        |> Expect.equal
                            ( [ ( "cutscene", "skippable" ), ( "cutscene", "skipped" ) ]
                            , [ ( "cutscene", "skippable" ), ( "cutscene", "unskippable" ), ( "cutscene", "unskippable" ) ]
                            )
            , test "true makes it skippable again" <|
                \_ ->
                    steps [ Escape ]
                        """
                        Cutscene.run(function():
                            Cutscene.set_skippable(false)
                            Cutscene.set_skippable(true)
                            log.value = "body"
                            Thread.wait_for(5)
                        end, function():
                            log.value = "skipped"
                        end)
                        """
                        |> Expect.equal [ ( "cutscene", "body" ), ( "cutscene", "skipped" ) ]
            , test "the next cutscene starts skippable" <|
                \_ ->
                    steps [ Tick 0, Escape ]
                        """
                        Cutscene.run(function(): Cutscene.set_skippable(false) end)
                        Cutscene.run(function():
                            log.value = "second"
                            Thread.wait_for(5)
                        end, function():
                            log.value = "skipped"
                        end)
                        """
                        |> Expect.equal [ ( "cutscene", "" ), ( "cutscene", "second" ), ( "cutscene", "skipped" ) ]
            , test "with no cutscene running it's an error" <|
                \_ ->
                    Zak.run "return Cutscene.set_skippable(false)" (cutsceneWorld "return nil")
                        |> Result.mapError Zak.errorProblem
                        |> Result.map Tuple.first
                        |> Expect.equal (Err (Problem "no cutscene is running"))
            , test "a value that isn't a bool is a TypeError" <|
                \_ ->
                    Zak.run "return Cutscene.set_skippable(1)" (cutsceneWorld "return nil")
                        |> Result.mapError Zak.errorProblem
                        |> Result.map Tuple.first
                        |> Expect.equal (Err (TypeError { expected = "a bool", got = Number 1 }))
            , test "wrong argument count" <|
                \_ ->
                    Zak.run "return Cutscene.set_skippable()" (cutsceneWorld "return nil")
                        |> Result.mapError Zak.errorProblem
                        |> Result.map Tuple.first
                        |> Expect.equal (Err (WrongArgCount { expected = 1, got = 0 }))
            ]
        , describe "skipping (ESC, Cutscene.skip())"
            [ test "stops the body and runs on_skip, which the cutscene then lasts as long as" <|
                \_ ->
                    steps [ Skip, Tick 1, Tick 0 ] skippable
                        |> Expect.equal [ ( "cutscene", "body" ), ( "cutscene", "skipped" ), ( "cutscene", "cleanup done" ), ( "on", "after" ) ]
            , test "silences everyone, so only what on_skip says is heard" <|
                \_ ->
                    let
                        world =
                            cutsceneWorld
                                """
                                Cutscene.run(function():
                                    Actor.say_line(Hero, "A long line.")
                                    Actor.say_line(Cook, "Another one.")
                                    Thread.wait_for(5)
                                end, function():
                                    Actor.say_line(Hero, "Skipped.")
                                end)
                                """
                                |> Zak.run "Actor.define(\"Hero\", {})\nActor.define(\"Cook\", {})"
                                |> (\ran ->
                                        case ran of
                                            Ok ( _, defined ) ->
                                                defined

                                            Err error ->
                                                Debug.todo (Zak.errorToString "" error)
                                   )
                                |> Calls.startGlobal callerOwner "caller" []
                    in
                    ( List.sort (GameState.lines world), GameState.lines (Cutscene.skip Game.cutsceneHost world) )
                        |> Expect.equal ( [ ( 1000, "A long line." ), ( 1001, "Another one." ) ], [ ( 1000, "Skipped." ) ] )
            , test "a second skip is ignored" <|
                \_ ->
                    steps [ Skip, Skip, Tick 1, Tick 0 ] skippable
                        |> Expect.equal [ ( "cutscene", "body" ), ( "cutscene", "skipped" ), ( "cutscene", "skipped" ), ( "cutscene", "cleanup done" ), ( "on", "after" ) ]
            , test "one without on_skip can't be skipped" <|
                \_ ->
                    steps [ Skip, Tick 1, Tick 0 ]
                        """
                        Cutscene.run(function():
                            log.value = "body"
                            Thread.wait_for(1)
                            log.value = "body done"
                        end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( "cutscene", "body" ), ( "cutscene", "body" ), ( "cutscene", "body done" ), ( "on", "after" ) ]
            , test "Cutscene.skip() at the end of the body runs on_skip, as DeloresDev's Diner dance does" <|
                \_ ->
                    steps [ Tick 1, Tick 1, Tick 0 ]
                        """
                        Cutscene.run(function():
                            Thread.wait_for(1)
                            log.value = "body"
                            Cutscene.skip()
                        end, function():
                            Thread.wait_for(1)
                            log.value = "cleanup"
                        end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( "cutscene", "" ), ( "cutscene", "body" ), ( "cutscene", "cleanup" ), ( "on", "after" ) ]
            , test "Cutscene.skip() before the body's first wait isn't undone when the body gets there" <|
                \_ ->
                    steps [ Skip, Tick 1, Tick 0 ]
                        """
                        Cutscene.run(function():
                            Cutscene.skip()
                            Thread.wait_for(5)
                            log.value = "body done"
                        end, function():
                            log.skips = log.skips + 1
                            Thread.wait_for(1)
                            log.value = "cleanup"
                        end)
                        log.value = String.format("after %d", [log.skips])
                        """
                        |> Expect.equal [ ( "cutscene", "" ), ( "cutscene", "" ), ( "cutscene", "cleanup" ), ( "on", "after 1" ) ]
            , test "an on_skip that fails before its first wait ends the cutscene" <|
                \_ ->
                    steps [ Skip, Tick 0 ]
                        """
                        Cutscene.run(function(): Thread.wait_for(5) end, function(): return missing end)
                        log.value = "after"
                        """
                        |> Expect.equal [ ( "cutscene", "" ), ( "on", "" ), ( "on", "after" ) ]
            , test "with no cutscene, it does nothing" <|
                \_ ->
                    steps [ Skip ] "log.value = \"idle\""
                        |> Expect.equal [ ( "on", "idle" ), ( "on", "idle" ) ]
            ]
        ]


{-| A body that waits a long time, and an `on_skip` that waits a second.
-}
skippable : String
skippable =
    """
    Cutscene.run(function():
        log.value = "body"
        Thread.wait_for(5)
        log.value = "not skipped"
    end, function():
        log.value = "skipped"
        Thread.wait_for(1)
        log.value = "cleanup done"
    end)
    log.value = "after"
    """


{-| The owner the tests' `caller` runs under: an actor's action, as a
verb does.
-}
callerOwner : String
callerOwner =
    Actor.actionThreadsOwner 1000


{-| A world with the engine's natives and the helpers `Delores/` defines,
a `log` table and a global `caller` whose body is `callerBody` (any
indentation: it's re-indented to fit).
-}
cutsceneWorld : String -> World Game
cutsceneWorld callerBody =
    let
        initial =
            Zak.init DefineHelpersFixture.testGame (GameNatives.natives ++ ActorNatives.natives ++ SceneNatives.natives ++ ThreadNatives.natives ++ CutsceneNatives.natives)
                |> DefineHelpersFixture.loadHelpers

        source =
            "let log = { value = \"\", skips = 0 }\nlet caller = function():\n" ++ reindent callerBody ++ "\n    return nil\nend"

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
    case Zak.run source (Tuple.second (Zak.takeEffects initial)) of
        Ok ( _, world ) ->
            Tuple.second (Zak.takeEffects world)

        Err error ->
            Debug.todo ("test script failed to run: " ++ Zak.errorToString "" error ++ "\n" ++ source)


{-| What happens between two looks at the game: a frame of `dt` seconds,
as `Main` runs one (`Cutscene.settle`, then the threads), a skip as
`Cutscene.skip()` makes one, or ESC.
-}
type Step
    = Tick Float
    | Skip
    | Escape


{-| Starts `caller` as a thread, as the engine starts a verb, then takes
each of `stepsToTake`: the input (`Game.input`) and `log.value`, right
after the start and after each step.
-}
steps : List Step -> String -> List ( String, String )
steps stepsToTake callerBody =
    let
        started =
            Calls.startGlobal callerOwner "caller" [] (cutsceneWorld callerBody)

        look world =
            ( case Game.input world of
                Game.InputOn ->
                    "on"

                Game.Yacking ->
                    "yacking"

                Game.Cutscene _ ->
                    "cutscene"

                Game.InputOff ->
                    "off"
            , case Zak.getGlobal "log" world |> Maybe.andThen (\log -> Zak.getField "value" log world) of
                Just (String value) ->
                    value

                _ ->
                    "?"
            )

        take step world =
            case step of
                Tick dt ->
                    Zak.tick dt (Cutscene.settle Game.cutsceneHost world) |> Tuple.second

                Skip ->
                    Cutscene.skip Game.cutsceneHost world

                Escape ->
                    Cutscene.skipByPlayer Game.cutsceneHost world
    in
    List.foldl
        (\step ( looks, world ) ->
            let
                next =
                    take step world
            in
            ( looks ++ [ look next ], next )
        )
        ( [ look started ], started )
        stepsToTake
        |> Tuple.first
