module Test.Engine.Natives.Yack exposing (suite)

import Dict
import Engine
import Engine.Conversation exposing (Waiting(..))
import Engine.Game as Game exposing (Game)
import Engine.Motor as Motor
import Engine.Natives.Actor as ActorNatives
import Engine.Natives.Game as GameNatives
import Engine.Natives.Thread as ThreadNatives
import Engine.Natives.Yack as YackNatives
import Engine.Yack as Yack
import Expect
import Set
import Test exposing (Test, describe, test)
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
            GameNatives.natives ++ ActorNatives.natives ++ ThreadNatives.natives ++ YackNatives.natives [ "Test" ]

        initial =
            Zak.init DefineHelpersFixture.testGame natives
                |> Zak.setThreadOwner Engine.gameThreadsOwner
                |> run "Actor.define(\"Delores\", {})\nActor.define(\"Sandy\", {})"
    in
    case Yack.parse "Test" source |> Result.andThen (\yack -> Yack.compile yack initial) of
        Ok ( yack, compiled ) ->
            compiled
                |> Zak.updateGame (\game -> { game | yacks = Dict.insert "Test" yack game.yacks })
                |> run script

        Err yackErrors ->
            Debug.todo (String.join "\n" (List.map (Yack.errorToString source) yackErrors))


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
        |> List.filterMap (\actor -> Motor.sayLine actor |> Maybe.map (\line -> ( actor.name, line.text )))


{-| Everyone stops talking, as if their lines had ended.
-}
silence : World Game -> World Game
silence =
    run "Actor.shut_up()"


{-| The menu's choices, while it's showing.
-}
menu : World Game -> List ( Int, String )
menu world =
    case (Zak.game world).conversation of
        Just conversation ->
            if conversation.waiting == Pick then
                List.map (\choice -> ( choice.slot, choice.text )) conversation.menu

            else
                []

        Nothing ->
            []


isRunning : World Game -> Bool
isRunning world =
    (Zak.game world).conversation /= Nothing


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
                    YackNatives.update w
            in
            ( saidSoFar ++ lines updated, silence updated )
        )
        ( [], world )
        (List.range 1 frames)


{-| Runs the conversation to the menu, from `started`.
-}
atMenu : World Game
atMenu =
    started |> YackNatives.update |> silence |> YackNatives.update


suite : Test
suite =
    describe "Engine.Natives.Yack"
        [ describe "Yack.start"
            [ test "doesn't run anything itself: the frame's update does" <|
                \_ ->
                    ( isRunning started, lines started )
                        |> Expect.equal ( True, [] )
            , test "from another label" <|
                \_ ->
                    worldWith willie "Yack.start(Delores, Sandy, Yacks.Test, \"late\")"
                        |> YackNatives.update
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
                        |> YackNatives.update
                        |> YackNatives.update
                        |> lines
                        |> Expect.equal [ ( "Delores", "Hi Willie." ) ]
            , test "the next one starts once no one is talking" <|
                \_ ->
                    started
                        |> YackNatives.update
                        |> silence
                        |> YackNatives.update
                        |> lines
                        |> Expect.equal [ ( "Sandy", "Hello Delores." ) ]
            , test "the menu shows at the next label, the first choice of each slot" <|
                \_ ->
                    menu atMenu
                        |> Expect.equal [ ( 1, "You're closing up late." ), ( 2, "How's business?" ) ]
            , test "the menu shows while the line before it is still playing" <|
                \_ ->
                    lines atMenu
                        |> Expect.equal [ ( "Sandy", "Hello Delores." ) ]
            , test "picking a choice: the player says it, and the conversation jumps to its label" <|
                \_ ->
                    let
                        picked =
                            atMenu |> silence |> YackNatives.choose 1
                    in
                    ( lines picked, picked |> YackNatives.update |> silence |> YackNatives.update |> lines )
                        |> Expect.equal ( [ ( "Delores", "You're closing up late." ) ], [ ( "Sandy", "Business is booming." ) ] )
            , test "with parrot off, the player doesn't say it" <|
                \_ ->
                    atMenu
                        |> silence
                        |> YackNatives.choose 2
                        |> YackNatives.update
                        |> silence
                        |> YackNatives.choose 1
                        |> lines
                        |> Expect.equal []
            , test "a slot the menu doesn't have does nothing" <|
                \_ ->
                    atMenu
                        |> YackNatives.choose 3
                        |> menu
                        |> Expect.equal [ ( 1, "You're closing up late." ), ( 2, "How's business?" ) ]
            , test "`-> exit` ends it, and the last line keeps playing" <|
                \_ ->
                    atMenu
                        |> silence
                        |> YackNatives.choose 1
                        |> silence
                        |> YackNatives.update
                        |> (\world -> ( isRunning world, lines world ))
                        |> Expect.equal ( False, [ ( "Sandy", "Business is booming." ) ] )
            , test "running off the end ends it" <|
                \_ ->
                    atMenu
                        |> silence
                        |> YackNatives.choose 2
                        |> YackNatives.update
                        |> silence
                        |> YackNatives.update
                        |> isRunning
                        |> Expect.equal False
            , test "Yack.stop() ends it" <|
                \_ ->
                    atMenu
                        |> run "Yack.stop()"
                        |> isRunning
                        |> Expect.equal False
            , test "a statement that isn't supported yet ends it, with an error" <|
                \_ ->
                    worldWith "=== start ===\nDelores: \"Hi\"\npause 1\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> YackNatives.update
                        |> silence
                        |> YackNatives.update
                        |> (\world -> ( isRunning world, errors world ))
                        |> Expect.equal ( False, [ "Yack error in Test.yack at line 3: `pause` isn't supported yet." ] )
            , test "a loop with nothing to wait on ends it, with an error" <|
                \_ ->
                    worldWith "=== start ===\n-> start\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> YackNatives.update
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
                        |> YackNatives.update
                        |> (\world -> ( isRunning world, errors world ))
                        |> Expect.equal ( False, [] )
            , test "one that isn't true or false is an error" <|
                \_ ->
                    worldWith "=== start ===\nDelores: \"a\" [1]\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> YackNatives.update
                        |> (\world -> ( isRunning world, errors world ))
                        |> Expect.equal ( False, [ "Yack error in Test.yack at line 2: This condition isn't `true` or `false`." ] )
            , test "a choice whose conditions are false isn't in the menu" <|
                \_ ->
                    worldWith "=== start ===\n1 \"a\" -> exit [false]\n2 \"b\" -> exit [true]\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> YackNatives.update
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
                        |> YackNatives.update
                        |> YackNatives.choose 2
                        |> YackNatives.update
                        |> run "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> YackNatives.update
                        |> (\world -> ( menu world, world |> YackNatives.choose 1 |> YackNatives.update |> menu ))
                        |> Expect.equal ( [ ( 1, "a" ), ( 2, "b" ), ( 3, "c" ) ], [ ( 2, "b" ), ( 3, "c" ) ] )
            , test "a [showonce] choice is spent once it's been shown" <|
                \_ ->
                    worldWith showOnceChoices "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> YackNatives.update
                        |> YackNatives.choose 2
                        |> YackNatives.update
                        |> run "Yack.start(Delores, Sandy, Yacks.Test)"
                        |> YackNatives.update
                        |> menu
                        |> Expect.equal [ ( 2, "b" ) ]
            , test "a [temponce] choice comes back in the next conversation" <|
                \_ ->
                    let
                        shown =
                            worldWith "=== start ===\n1 \"a\" -> start [temponce]\n2 \"b\" -> start\n3 \"c\" -> exit\n" "Yack.start(Delores, Sandy, Yacks.Test)"
                                |> YackNatives.update
                                |> YackNatives.choose 2
                                |> YackNatives.update
                    in
                    ( menu shown, shown |> YackNatives.choose 3 |> YackNatives.update |> run "Yack.start(Delores, Sandy, Yacks.Test)" |> YackNatives.update |> menu )
                        |> Expect.equal ( [ ( 2, "b" ), ( 3, "c" ) ], [ ( 1, "a" ), ( 2, "b" ), ( 3, "c" ) ] )
            , test "the flags are the player's: by yack, actor, label and position" <|
                \_ ->
                    let
                        spent =
                            worldWith showOnceChoices "Yack.start(Delores, Sandy, Yacks.Test)"
                                |> YackNatives.update
                                |> YackNatives.choose 2
                                |> YackNatives.update
                    in
                    ( Set.toList (Zak.game spent).yackOnce
                    , spent |> run "Yack.start(Sandy, Delores, Yacks.Test)" |> YackNatives.update |> menu
                    )
                        |> Expect.equal ( [ ( "Test", "Delores", ( "start", 1 ) ) ], [ ( 1, "a" ), ( 2, "b" ) ] )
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
                                |> YackNatives.update
                    in
                    ( lines world, world |> Zak.tick 1 |> Tuple.second |> YackNatives.update |> lines )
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
                                |> Engine.startGlobalThread Engine.gameThreadsOwner "waiter" []

                        logged world =
                            Zak.run "return log.value" world |> Result.map Tuple.first |> Result.withDefault Nil
                    in
                    ( waiting |> Zak.tick 0 |> Tuple.second |> logged
                    , waiting |> run "Yack.stop()" |> Zak.tick 0 |> Tuple.second |> logged
                    )
                        |> Expect.equal ( String "waiting", String "done" )
            ]
        ]
