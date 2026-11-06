module Test.Engine.Conversation exposing (suite)

import Dict
import Engine.Actor as Actor
import Engine.Boot as Boot
import Engine.Conversation as Conversation
import Engine.Cutscene as Cutscene
import Engine.Game as Game exposing (Game)
import Engine.Motor as Motor
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Cutscene as CutsceneNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Thread as ThreadNatives
import Engine.Natives.Yack as YackNatives
import Engine.Yack.Compiler as Compiler
import Expect
import Set
import Test exposing (Test, describe, test)
import Test.Engine.Calls as Calls
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Zak exposing (Effect(..), LogLevel(..), Value(..), World)


{-| Willie's yack, as in `Delores/Yacks/Willie.yack`, with Sandy for
Willie and one more choice in slot 1, which never shows.
-}
willie : String
willie =
    """=== start ===
Delores: "Hi Willie."
Sandy: "Hello Delores."

1 "You're closing up late." -> late
1 "Never shown." -> late
2 "How's business?" -> busy

=== late ===
Sandy: "Business is booming."
-> exit

=== busy ===
parrot off
Sandy: "Busy."
"""


{-| A world with Delores and Sandy, the yack `source` as `Yacks.Test`,
and `script` run into it.
-}
worldWith : String -> String -> World Game
worldWith source script =
    let
        natives =
            GameNatives.natives ++ ActorNatives.natives ++ ThreadNatives.natives ++ CutsceneNatives.natives ++ YackNatives.natives [ "Test" ]

        initial =
            Zak.init DefineHelpersFixture.testGame natives
                |> Zak.setThreadOwner Boot.gameThreadsOwner
                |> run "Actor.define(\"Delores\", {})\nActor.define(\"Sandy\", {})"
    in
    case Compiler.parse "Test" source |> Result.andThen (\yack -> Compiler.compile yack initial) of
        Ok ( yack, compiled ) ->
            compiled
                |> Zak.updateGame (\game -> { game | conversations = Conversation.init (Dict.singleton "Test" yack) })
                |> run script

        Err yackErrors ->
            Debug.todo (String.join "\n" (List.map (Compiler.errorToString source) yackErrors))


run : String -> World Game -> World Game
run script world =
    case Zak.run script world of
        Ok ( _, ran ) ->
            ran

        Err error ->
            Debug.todo ("test script failed: " ++ Zak.errorToString script error)


started : World Game
started =
    worldWith willie "Yack.start(Delores, Sandy, Yacks.Test)"


{-| Who is saying what, by name.
-}
lines : World Game -> List ( String, String )
lines world =
    (Zak.game world).actors
        |> Dict.values
        |> List.filterMap (\actor -> Actor.characterData actor |> Maybe.andThen Motor.sayLine |> Maybe.map (\line -> ( actor.name, line.text )))


{-| Everyone stops talking, as if their lines had ended.
-}
shutUp : World Game -> World Game
shutUp =
    run "Actor.shut_up()"


{-| The menu's choices, while it's showing.
-}
menu : World Game -> List ( Int, String )
menu world =
    case Conversation.menu (Zak.game world).conversations of
        Just shown ->
            List.map (\choice -> ( choice.slot, choice.text )) shown.choices

        Nothing ->
            []


{-| One frame of the conversation (`Conversation.update`).
-}
frame : World Game -> World Game
frame =
    Conversation.update Game.conversationHost 0


{-| The player picks `slot` (`Conversation.choose`).
-}
choose : Int -> World Game -> World Game
choose =
    Conversation.choose Game.conversationHost


isRunning : World Game -> Bool
isRunning world =
    Conversation.isRunning (Zak.game world).conversations


errors : World Game -> List String
errors world =
    Zak.takeEffects world
        |> Tuple.first
        |> List.filterMap
            (\effect ->
                case effect of
                    Log LogError message ->
                        Just message

                    _ ->
                        Nothing
            )


{-| The test scripts' `log.value`.
-}
logged : World Game -> String
logged world =
    case Zak.run "return log.value" world of
        Ok ( String value, _ ) ->
            value

        _ ->
            "?"


{-| A menu whose first choice is `[once]`.
-}
onceChoices : String
onceChoices =
    "=== start ===\n1 \"a\" -> start [once]\n2 \"b\" -> exit\n3 \"c\" -> exit\n"


{-| A menu whose first choice is `[showonce]`.
-}
showOnceChoices : String
showOnceChoices =
    "=== start ===\n1 \"a\" -> start [showonce]\n2 \"b\" -> exit\n"


{-| Runs `frames` frames, everyone falling silent after each: the lines
said, in order, and the world after.
-}
said : Int -> World Game -> ( List ( String, String ), World Game )
said frames world =
    List.foldl
        (\_ ( saidSoFar, w ) ->
            let
                updated =
                    frame w
            in
            ( saidSoFar ++ lines updated, shutUp updated )
        )
        ( [], world )
        (List.range 1 frames)


{-| Runs the conversation to the menu, from `started`.
-}
atMenu : World Game
atMenu =
    started |> frame |> shutUp |> frame |> shutUp |> frame


{-| Willie's yack at its menu, started inside a cutscene, as DeloresDev's
opening starts Natalie's, with an `on_skip` that sets `log.value`.
-}
atMenuInCutscene : World Game
atMenuInCutscene =
    worldWith willie
        """
        let log = { value = "" }
        let opening = function():
            Cutscene.run(function():
                Yack.start(Delores, Sandy, Yacks.Test)
                Thread.wait_while_yacking()
            end, function():
                log.value = "skipped"
            end)
            return nil
        end
        """
        |> Calls.startGlobal Boot.gameThreadsOwner "opening" []
        |> frame
        |> shutUp
        |> frame
        |> shutUp
        |> frame


{-| The input (`Game.input`), by name.
-}
inputName : World Game -> String
inputName world =
    case Game.input world of
        Game.InputOn ->
            "on"

        Game.Yacking ->
            "yacking"

        Game.Cutscene _ ->
            "cutscene"

        Game.InputOff ->
            "off"


suite : Test
suite =
    describe "Engine.Conversation"
        [ describe "Yack.start (Engine.Natives.Yack)"
            [ test "no save is taken while a conversation runs (Engine.Game.canSave)" <|
                \_ ->
                    Game.canSave started
                        |> Expect.equal False
            , test "doesn't run anything itself: the frame's update does" <|
                \_ ->
                    ( isRunning started, lines started )
                        |> Expect.equal ( True, [] )
            , test "from another label" <|
                \_ ->
                    worldWith willie "Yack.start(Delores, Sandy, Yacks.Test, \"late\")"
                        |> frame
                        |> lines
                        |> Expect.equal [ ( "Sandy", "Business is booming." ) ]
            , test "while a conversation is running is an error" <|
                \_ ->
                    Zak.run "Yack.start(Delores, Sandy, Yacks.Test)" started
                        |> Result.map (always ())
                        |> Result.mapError (Zak.errorToString "")
                        |> Expect.err
            , test "a label the yack doesn't have is an error" <|
                \_ ->
                    Zak.run "Yack.start(Delores, Sandy, Yacks.Test, \"nowhere\")" (worldWith willie "")
                        |> Result.map (always ())
                        |> Result.mapError Zak.errorProblem
                        |> Expect.equal (Err (Zak.Problem "Test has no label named nowhere"))
            , test "`Yacks` names every yack" <|
                \_ ->
                    Zak.run "return Yacks.Test" (worldWith willie "")
                        |> Result.map Tuple.first
                        |> Result.mapError (Zak.errorToString "")
                        |> Expect.equal (Ok (String "Test"))
            ]
        , describe "running"
            [ test "a say line waits for the one before it" <|
                \_ ->
                    started
                        |> frame
                        |> frame
                        |> lines
                        |> Expect.equal [ ( "Delores", "Hi Willie." ) ]
            , test "the next one starts once no one is talking" <|
                \_ ->
                    started
                        |> frame
                        |> shutUp
                        |> frame
                        |> lines
                        |> Expect.equal [ ( "Sandy", "Hello Delores." ) ]
            , test "the menu shows at the next label, the first choice of each slot" <|
                \_ ->
                    menu atMenu
                        |> Expect.equal [ ( 1, "You're closing up late." ), ( 2, "How's business?" ) ]
            , test "the menu waits for the line before it" <|
                \_ ->
                    started
                        |> frame
                        |> shutUp
                        |> frame
                        |> (\world -> ( lines world, menu world ))
                        |> Expect.equal ( [ ( "Sandy", "Hello Delores." ) ], [] )
            , test "picking a choice: the player says it, and the conversation jumps to its label" <|
                \_ ->
                    let
                        picked =
                            atMenu |> shutUp |> choose 1
                    in
                    ( lines picked, picked |> frame |> shutUp |> frame |> lines )
                        |> Expect.equal ( [ ( "Delores", "You're closing up late." ) ], [ ( "Sandy", "Business is booming." ) ] )
            , test "with parrot off, the player doesn't say it" <|
                \_ ->
                    atMenu
                        |> shutUp
                        |> choose 2
                        |> frame
                        |> shutUp
                        |> choose 1
                        |> lines
                        |> Expect.equal []
            , test "a slot the menu doesn't have does nothing" <|
                \_ ->
                    atMenu
                        |> choose 3
                        |> menu
                        |> Expect.equal [ ( 1, "You're closing up late." ), ( 2, "How's business?" ) ]
            , test "`-> exit` ends it, and the last line keeps playing" <|
                \_ ->
                    atMenu
                        |> shutUp
                        |> choose 1
                        |> shutUp
                        |> frame
                        |> (\world -> ( isRunning world, lines world ))
                        |> Expect.equal ( False, [ ( "Sandy", "Business is booming." ) ] )
            , test "running off the end ends it" <|
                \_ ->
                    atMenu
                        |> shutUp
                        |> choose 2
                        |> frame
                        |> shutUp
                        |> frame
                        |> isRunning
                        |> Expect.equal False
            , test "Yack.stop() ends it" <|
                \_ ->
                    atMenu
                        |> run "Yack.stop()"
                        |> isRunning
                        |> Expect.equal False
            , test "Game.is_input_off() is true while it runs, and false once it has ended" <|
                \_ ->
                    let
                        inputOff world =
                            Zak.run "return Game.is_input_off()" world |> Result.map Tuple.first |> Result.toMaybe
                    in
                    ( inputOff atMenu, inputOff (run "Yack.stop()" atMenu) )
                        |> Expect.equal ( Just (Bool True), Just (Bool False) )
            , test "the input is Yacking while it runs, and back on once it has ended" <|
                \_ ->
                    ( inputName atMenu, inputName (run "Yack.stop()" atMenu) )
                        |> Expect.equal ( "yacking", "on" )
            , test "inside a cutscene, the input is Yacking, and Cutscene once it has ended" <|
                \_ ->
                    ( inputName atMenuInCutscene, inputName (run "Yack.stop()" atMenuInCutscene) )
                        |> Expect.equal ( "yacking", "cutscene" )
            , test "skipping the cutscene it's in ends it, and runs the cutscene's on_skip" <|
                \_ ->
                    let
                        skipped =
                            Cutscene.skip Game.cutsceneHost atMenuInCutscene
                    in
                    ( ( isRunning atMenuInCutscene, menu atMenuInCutscene /= [] ), ( isRunning skipped, logged skipped ) )
                        |> Expect.equal ( ( True, True ), ( False, "skipped" ) )
            , test "a cutscene can't start during it" <|
                \_ ->
                    atMenu
                        |> run "let opening = function():\n    Cutscene.run(function(): return nil end)\n    return nil\nend"
                        |> Calls.startGlobal Boot.gameThreadsOwner "opening" []
                        |> (\world -> ( Cutscene.isRunning (Zak.game world).cutscene, List.length (errors world) ))
                        |> Expect.equal ( False, 1 )
            , test "one started inside a Thread.with_input_off block is Yacking, and the block's InputOff shows again once it has ended" <|
                \_ ->
                    let
                        blocked =
                            atMenu
                                |> run "let hold = function(): Thread.wait_for(10) end"
                                |> Calls.startGlobal Game.inputOffThreadsOwner "hold" []
                    in
                    ( inputName blocked, inputName (run "Yack.stop()" blocked) )
                        |> Expect.equal ( "yacking", "off" )
            , test "a loop with nothing to wait on ends it, with an error" <|
                \_ ->
                    worldWith "=== start ===\n-> start\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> frame
                        |> (\world -> ( isRunning world, List.length (errors world) ))
                        |> Expect.equal ( False, 1 )
            ]
        , describe "conditions"
            [ test "a line runs only when its conditions are true" <|
                \_ ->
                    worldWith "=== start ===\nDelores: \"a\" [1 < 2]\nSandy: \"b\" [1 > 2]\nDelores: \"c\"\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> said 3
                        |> Tuple.first
                        |> Expect.equal [ ( "Delores", "a" ), ( "Delores", "c" ) ]
            , test "the first false one stops there: the rest aren't called" <|
                \_ ->
                    worldWith "=== start ===\nDelores: \"a\" [false] [not_defined]\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> frame
                        |> (\world -> ( isRunning world, errors world ))
                        |> Expect.equal ( False, [] )
            , test "one that isn't true or false is an error" <|
                \_ ->
                    worldWith "=== start ===\nDelores: \"a\" [1]\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> frame
                        |> (\world -> ( isRunning world, errors world ))
                        |> Expect.equal ( False, [ "Yack error in Test.yack at line 2: This condition isn't `true` or `false`." ] )
            , test "a choice whose conditions are false isn't in the menu" <|
                \_ ->
                    worldWith "=== start ===\n1 \"a\" -> exit [false]\n2 \"b\" -> exit [true]\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> frame
                        |> menu
                        |> Expect.equal [ ( 2, "b" ) ]
            ]
        , describe "once flags"
            [ test "a [once] line runs in the first conversation only" <|
                \_ ->
                    let
                        ( first, afterFirst ) =
                            worldWith "=== start ===\nDelores: \"first\" [once]\nDelores: \"again\"\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                                |> said 3
                    in
                    ( first, afterFirst |> run "Yack.start(Delores, Sandy, Yacks.Test)" |> said 2 |> Tuple.first )
                        |> Expect.equal ( [ ( "Delores", "first" ), ( "Delores", "again" ) ], [ ( "Delores", "again" ) ] )
            , test "a [once] goto jumps the first time only" <|
                \_ ->
                    let
                        source =
                            "=== start ===\n-> skip [once]\nDelores: \"not skipped\"\n=== skip ===\nDelores: \"end\"\n"

                        ( first, afterFirst ) =
                            worldWith source "Yack.start(Delores, Sandy, Yacks.Test)" |> said 2
                    in
                    ( first, afterFirst |> run "Yack.start(Delores, Sandy, Yacks.Test)" |> said 3 |> Tuple.first )
                        |> Expect.equal ( [ ( "Delores", "end" ) ], [ ( "Delores", "not skipped" ), ( "Delores", "end" ) ] )
            , test "a [once] choice is spent when it's picked, not when it's shown" <|
                \_ ->
                    worldWith onceChoices "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> frame
                        |> choose 2
                        |> shutUp
                        |> frame
                        |> run "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> frame
                        |> (\world -> ( menu world, world |> choose 1 |> shutUp |> frame |> menu ))
                        |> Expect.equal ( [ ( 1, "a" ), ( 2, "b" ), ( 3, "c" ) ], [ ( 2, "b" ), ( 3, "c" ) ] )
            , test "a [showonce] choice is spent once it's been shown" <|
                \_ ->
                    worldWith showOnceChoices "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> frame
                        |> choose 2
                        |> shutUp
                        |> frame
                        |> run "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> frame
                        |> menu
                        |> Expect.equal [ ( 2, "b" ) ]
            , test "a [temponce] choice comes back in the next conversation" <|
                \_ ->
                    let
                        shown =
                            worldWith "=== start ===\n1 \"a\" -> start [temponce]\n2 \"b\" -> start\n3 \"c\" -> exit\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                                |> frame
                                |> choose 2
                                |> shutUp
                                |> frame
                    in
                    ( menu shown, shown |> choose 3 |> shutUp |> frame |> run "Yack.start(Delores, Sandy, Yacks.Test)" |> frame |> menu )
                        |> Expect.equal ( [ ( 2, "b" ), ( 3, "c" ) ], [ ( 1, "a" ), ( 2, "b" ), ( 3, "c" ) ] )
            , test "the flags are the player's: by yack, actor, label and position" <|
                \_ ->
                    let
                        spent =
                            worldWith showOnceChoices "Yack.start(Delores, Sandy, Yacks.Test)"
                                |> frame
                                |> choose 2
                                |> shutUp
                                |> frame
                    in
                    ( Set.toList (Conversation.onceFlags (Zak.game spent).conversations)
                    , spent |> run "Yack.start(Sandy, Delores, Yacks.Test)" |> frame |> menu
                    )
                        |> Expect.equal ( [ ( "Test", "Delores", ( "start", 1 ) ) ], [ ( 1, "a" ), ( 2, "b" ) ] )
            ]
        , describe "code blocks"
            [ test "the conversation waits for one, and its waits work" <|
                \_ ->
                    let
                        ran =
                            worldWith "=== start ===\n{ log.value = \"a\"\n  Thread.wait_for(1)\n  log.value = \"b\" }\nDelores: \"after\"\n" "let log = { value = \"\" }\nYack.start(Delores, Sandy, Yacks.Test)"
                                |> frame
                    in
                    ( ( logged ran, lines ran ), ran |> Zak.tick 1 |> Tuple.second |> frame |> (\world -> ( logged world, lines world )) )
                        |> Expect.equal ( ( "a", [] ), ( "b", [ ( "Delores", "after" ) ] ) )
            , test "one doesn't wait for earlier speech" <|
                \_ ->
                    worldWith "=== start ===\nDelores: \"hi\"\n{ log.value = \"ran\" }\n" "let log = { value = \"\" }\nYack.start(Delores, Sandy, Yacks.Test)"
                        |> frame
                        |> (\world -> ( lines world, logged world ))
                        |> Expect.equal ( [ ( "Delores", "hi" ) ], "ran" )
            , test "an error before its first wait ends the conversation" <|
                \_ ->
                    worldWith "=== start ===\n{ not_defined() }\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> frame
                        |> (\world -> ( isRunning world, List.map (\message -> ( String.startsWith "Yack error in Test.yack: " message, String.contains "line 2" message )) (errors world) ))
                        |> Expect.equal ( False, [ ( True, True ) ] )
            , test "Yack.stop() stops its threads" <|
                \_ ->
                    let
                        waiting =
                            worldWith "=== start ===\n{ Thread.wait_for(10) }\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                                |> frame
                    in
                    ( Zak.hasThreads Conversation.yackThreadsOwner waiting, waiting |> run "Yack.stop()" |> Zak.hasThreads Conversation.yackThreadsOwner )
                        |> Expect.equal ( True, False )
            ]
        , describe "pause and waitfor"
            [ test "pause waits its seconds, counted from the next frame" <|
                \_ ->
                    let
                        frames n =
                            List.foldl (\_ world -> Conversation.update Game.conversationHost 0.5 world) (worldWith "=== start ===\npause 1\nDelores: \"after\"\n" "Yack.start(Delores, Sandy, Yacks.Test)") (List.range 1 n)
                    in
                    ( lines (frames 2), lines (frames 3) )
                        |> Expect.equal ( [], [ ( "Delores", "after" ) ] )
            , test "pause waits for the line before it, then its seconds" <|
                \_ ->
                    let
                        frames n world =
                            List.foldl (\_ w -> Conversation.update Game.conversationHost 0.5 w) world (List.range 1 n)

                        talking =
                            worldWith "=== start ===\nDelores: \"hi\"\npause 1\nSandy: \"after\"\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                                |> frames 4
                    in
                    ( lines talking, talking |> shutUp |> frames 2 |> lines, talking |> shutUp |> frames 3 |> lines )
                        |> Expect.equal ( [ ( "Delores", "hi" ) ], [], [ ( "Sandy", "after" ) ] )
            , test "waitfor waits until the actor stops talking" <|
                \_ ->
                    let
                        waiting =
                            worldWith "=== start ===\nwaitfor Sandy\n{ log.value = \"done\" }\n" "let log = { value = \"\" }\nActor.say_line(Sandy, \"Blah blah.\")\nYack.start(Delores, Sandy, Yacks.Test)"
                                |> frame
                    in
                    ( logged waiting, waiting |> shutUp |> frame |> logged )
                        |> Expect.equal ( "", "done" )
            ]
        , describe "if"
            [ test "if, else if, else" <|
                \_ ->
                    [ 1, 2, 3 ]
                        |> List.map
                            (\n ->
                                worldWith
                                    "=== start ===\nif n == 1:\n    Delores: \"one\"\nelse if n == 2:\n    Delores: \"two\"\nelse:\n    Delores: \"other\"\nend\nDelores: \"after\"\n"
                                    ("let n = " ++ String.fromInt n ++ "\nYack.start(Delores, Sandy, Yacks.Test)")
                                    |> said 3
                                    |> Tuple.first
                                    |> List.map Tuple.second
                            )
                        |> Expect.equal [ [ "one", "after" ], [ "two", "after" ], [ "other", "after" ] ]
            , test "if once: the first conversation only" <|
                \_ ->
                    let
                        ( first, afterFirst ) =
                            worldWith "=== start ===\nif once:\n    Delores: \"first\"\nend\nDelores: \"always\"\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                                |> said 3
                    in
                    ( List.map Tuple.second first, afterFirst |> run "Yack.start(Delores, Sandy, Yacks.Test)" |> said 3 |> Tuple.first |> List.map Tuple.second )
                        |> Expect.equal ( [ "first", "always" ], [ "always" ] )
            , test "an if among choices doesn't end the menu" <|
                \_ ->
                    [ "true", "false" ]
                        |> List.map
                            (\showB ->
                                worldWith "=== start ===\n1 \"a\" -> exit\nif show_b:\n    2 \"b\" -> exit\nend\n3 \"c\" -> exit\n" ("let show_b = " ++ showB ++ "\nYack.start(Delores, Sandy, Yacks.Test)")
                                    |> frame
                                    |> menu
                                    |> List.map Tuple.first
                            )
                        |> Expect.equal [ [ 1, 2, 3 ], [ 1, 3 ] ]
            ]
        , describe "the game's handlers"
            [ test "the conversation waits for Game.on_yack_started" <|
                \_ ->
                    let
                        world =
                            worldWith willie
                                """
                                Game.on_yack_started = function(actor, other):
                                    Thread.wait_for(1)
                                    return nil
                                end
                                Yack.start(Delores, Sandy, Yacks.Test)
                                """
                                |> frame
                    in
                    ( lines world, world |> Zak.tick 1 |> Tuple.second |> frame |> lines )
                        |> Expect.equal ( [], [ ( "Delores", "Hi Willie." ) ] )
            , test "Game.on_yack_ended gets both actors when it ends" <|
                \_ ->
                    worldWith willie
                        """
                        let ended = { names = "" }
                        Game.on_yack_ended = function(actor, other):
                            ended.names = String.format("%s %s", [actor._key, other._key])
                            return nil
                        end
                        Yack.start(Delores, Sandy, Yacks.Test)
                        """
                        |> run "Yack.stop()"
                        |> Zak.run "return ended.names"
                        |> Result.map Tuple.first
                        |> Result.mapError (Zak.errorToString "")
                        |> Expect.equal (Ok (String "Delores Sandy"))
            , test "Thread.wait_while_yacking() waits until it ends" <|
                \_ ->
                    let
                        waiting =
                            worldWith willie
                                """
                                let log = { value = "waiting" }
                                let waiter = function():
                                    Thread.wait_while_yacking()
                                    log.value = "done"
                                    return nil
                                end
                                Yack.start(Delores, Sandy, Yacks.Test)
                                """
                                |> Calls.startGlobal Boot.gameThreadsOwner "waiter" []
                    in
                    ( waiting |> Zak.tick 0 |> Tuple.second |> logged
                    , waiting |> run "Yack.stop()" |> Zak.tick 0 |> Tuple.second |> logged
                    )
                        |> Expect.equal ( "waiting", "done" )
            ]
        ]
