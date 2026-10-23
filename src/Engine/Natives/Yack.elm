module Engine.Natives.Yack exposing (choose, natives, update)

{-| Conversations: the `Yack` natives that start and stop them, the
`Yacks` table naming them, and the runner (`update`, `choose`) that plays
the one in `Game.conversation`, DeloresDev's `startYack`/`endYack`/
`yackChoice` (`design/Yack.md`, "The runtime").

A conversation runs statement after statement, every frame, until one
has to wait (`Engine.Conversation.Waiting`).

A code block runs as a thread of `Engine.yackThreadsOwner`, which the
conversation waits for. One that fails after its first wait is dropped
by `Zak.tick`, whose error has the `.yack` line but not the file (a
thread error carries no file), and the conversation carries on as if it
had ended: telling the two apart needs `Zak` to say which thread
failed.

-}

import Array
import Dict
import Engine exposing (ActorId)
import Engine.Actor as Actor
import Engine.Conversation as Conversation exposing (Conversation, OnceKey, Waiting(..))
import Engine.Game as Game exposing (Game)
import Engine.Motor as Motor
import Engine.Natives.Shared as Shared
import Engine.Yack as Yack exposing (Command(..), Once(..), Statement, Yack)
import List.Extra
import List.Zipper as Zipper
import Set
import Zak exposing (LogLevel(..), Problem(..), Value(..), World)


{-| The most steps (`step`: a statement, or a wait that's over) a
conversation takes in one frame, so a loop of gotos with nothing in it to
wait on stops with an error, not a hang.
-}
maxStepsPerFrame : Int
maxStepsPerFrame =
    1000


{-| `Yack.start`, `Yack.stop`, and `Yacks`, one field per yack in
`yackNames`, each holding its name: `Yacks.Willie` is `"Willie"`.
-}
natives : List String -> List ( String, Zak.Native Game )
natives yackNames =
    [ ( "Yack"
      , Zak.nativeTable
            [ ( "start", Zak.nativeFunction start )
            , ( "stop", Zak.nativeFunction stop )
            ]
      )
    , ( "Yacks", Zak.nativeTable (List.map (\name -> ( name, Zak.nativeConstant (String name) )) yackNames) )
    ]



-- NATIVES


{-| `Yack.start(actor, other, yack)` or `Yack.start(actor, other, yack,
label)`, DeloresDev's `startYack(actor1, actor2, "Yack:label")`: starts
the conversation `yack` (`Yacks.Willie`) between `actor`, the player's
side, and `other`, from `label`, or from `start`. It doesn't wait: the
caller waits with `Thread.wait_while_yacking()`.

The game's `Game.on_yack_started(actor, other)` runs first, as a thread
of `Engine.yackThreadsOwner`, and the conversation waits for it, so the
actors are done turning to each other before the first line. Starting a
conversation while one is running is an error, as a cutscene inside a
cutscene would be.

-}
start : List Value -> World Game -> Result Problem ( Value, World Game )
start args world =
    case args of
        [ actorValue, otherValue, String name ] ->
            startAt actorValue otherValue name "start" world

        [ actorValue, otherValue, String name, String label ] ->
            startAt actorValue otherValue name label world

        [ _, _, other ] ->
            Err (TypeError { expected = "a yack's name (Yacks.Willie)", got = other })

        [ _, _, _, other ] ->
            Err (TypeError { expected = "a label's name", got = other })

        _ ->
            Err (WrongArgCount { expected = 3, got = List.length args })


startAt : Value -> Value -> String -> String -> World Game -> Result Problem ( Value, World Game )
startAt actorValue otherValue name label world =
    let
        game =
            Zak.game world
    in
    if game.conversation /= Nothing then
        Err (Problem "a conversation is already running")

    else
        Result.map3
            (\actor other yack -> ( actor.id, other.id, yack ))
            (Shared.gameActor world actorValue)
            (Shared.gameActor world otherValue)
            (Dict.get name game.yacks |> Result.fromMaybe (Problem ("there's no yack named " ++ name)))
            |> Result.andThen
                (\( actor, other, yack ) ->
                    case Dict.get label yack.labels of
                        Just next ->
                            startedHandler actorValue otherValue world
                                |> Result.map
                                    (\( waiting, started ) ->
                                        ( Nil
                                        , Zak.updateGame (\g -> { g | conversation = Just (Conversation.init name actor other next waiting) }) started
                                        )
                                    )

                        Nothing ->
                            Err (Problem (name ++ " has no label named " ++ label))
                )


{-| Starts `Game.on_yack_started(actor, other)`, if the game set one, and
what the conversation waits for: its thread, or nothing. An error before
its first wait is `Yack.start`'s, as `Thread.with_input_off`'s body's is.
-}
startedHandler : Value -> Value -> World Game -> Result Problem ( Waiting, World Game )
startedHandler actorValue otherValue world =
    case Engine.handler "Game" "on_yack_started" world of
        Just handler ->
            Zak.startThread Engine.yackThreadsOwner handler [ actorValue, otherValue ] world
                |> Result.map (Tuple.mapFirst ThreadEnd)
                |> Result.mapError Zak.errorProblem

        Nothing ->
            Ok ( Ready, world )


{-| `Yack.stop()`, DeloresDev's `endYack()`: ends the conversation that's
running, if one is.
-}
stop : List Value -> World Game -> Result Problem ( Value, World Game )
stop args world =
    case args of
        [] ->
            Ok ( Nil, end world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })



-- RUNNING


{-| Runs the conversation, if one is running, until it has to wait or
ends. Every frame, after the threads have run, so it sees a thread that
ended this frame, and a `Yack.start` a script just called.
-}
update : Float -> World Game -> World Game
update dt world =
    let
        game =
            Zak.game world
    in
    case game.conversation |> Maybe.andThen (\conversation -> Dict.get conversation.yack game.yacks |> Maybe.map (Tuple.pair conversation)) of
        Just ( conversation, yack ) ->
            run dt maxStepsPerFrame yack conversation world

        Nothing ->
            world


{-| The player picks the choice in `slot` (keys 1 to 9, or a click): its
`[once]` is spent, the player says it, if `parrot` is on, and the
conversation jumps to its label. Nothing happens while no menu is
showing, or for a slot it doesn't have.
-}
choose : Int -> World Game -> World Game
choose slot world =
    let
        game =
            Zak.game world
    in
    case game.conversation |> Maybe.andThen (\conversation -> Dict.get conversation.yack game.yacks |> Maybe.map (Tuple.pair conversation)) of
        Just ( conversation, yack ) ->
            case ( conversation.waiting, List.Extra.find (\choice -> choice.slot == slot) conversation.menu ) of
                ( Pick, Just choice ) ->
                    (case Array.get choice.statement yack.statements of
                        Just statement ->
                            spendOnce yack conversation statement world

                        Nothing ->
                            world
                    )
                        |> (if conversation.parrot then
                                say conversation.actor choice.text

                            else
                                identity
                           )
                        |> save { conversation | menu = [], next = choice.target, waiting = Ready }

                _ ->
                    world

        Nothing ->
            world


{-| What one statement leaves the runner with: carry on, at the
conversation as it now is, or stop for this frame (waiting, ended or
failed).
-}
type Step
    = Continue Conversation (World Game)
    | Stop (World Game)


{-| Runs the conversation step after step, until one stops it, at most
`steps` of them. It only calls itself, so a long run doesn't grow the
stack.
-}
run : Float -> Int -> Yack Value -> Conversation -> World Game -> World Game
run dt steps yack conversation world =
    if steps <= 0 then
        fail yack (": it took " ++ String.fromInt maxStepsPerFrame ++ " steps in one frame. Is there a loop with no say line or menu in it?") world

    else
        case step dt yack conversation world of
            Continue next stepped ->
                run dt (steps - 1) yack next stepped

            Stop stopped ->
                stopped


step : Float -> Yack Value -> Conversation -> World Game -> Step
step dt yack conversation world =
    case conversation.waiting of
        Pick ->
            Stop (save conversation world)

        Conversation.Pause left ->
            -- A pause counts from the frame after it starts, as
            -- `Thread.wait_for` does.
            if left - dt > 0 then
                Stop (save { conversation | waiting = Conversation.Pause (left - dt) } world)

            else
                Continue { conversation | waiting = Ready } world

        ActorIdle id ->
            case Game.actor id (Zak.game world) of
                Just actor ->
                    if Motor.isWalking actor || Motor.isTalking actor then
                        Stop (save conversation world)

                    else
                        Continue { conversation | waiting = Ready } world

                Nothing ->
                    Continue { conversation | waiting = Ready } world

        ThreadEnd thread ->
            if Zak.isThreadRunning thread world then
                Stop (save conversation world)

            else
                Continue { conversation | waiting = Ready } world

        Silence ->
            if List.any Motor.isTalking (Dict.values (Zak.game world).actors) then
                Stop (save conversation world)

            else
                case Array.get conversation.next yack.statements |> Maybe.map (\statement -> ( statement, statement.command )) of
                    Just ( statement, Say line ) ->
                        case speak statement line world of
                            Ok spoken ->
                                Continue { conversation | next = conversation.next + 1, waiting = Ready } spoken

                            Err message ->
                                Stop (fail yack message world)

                    _ ->
                        Continue { conversation | waiting = Ready } world

        Ready ->
            case Array.get conversation.next yack.statements of
                Just statement ->
                    runStatement yack conversation statement world

                Nothing ->
                    -- Off the end, or `-> exit`.
                    if List.isEmpty conversation.menu then
                        Stop (end world)

                    else
                        Stop (showMenu yack conversation world)


{-| Runs the statement at `conversation.next`, if it passes (`passes`). A
choice adds itself to the menu; an `if` or an `else` jumps or carries
on, menu or not; anything else shows the menu if there is one, as a
label does, instead of running.
-}
runStatement : Yack Value -> Conversation -> Statement Value -> World Game -> Step
runStatement yack conversation statement world =
    case passes yack conversation statement world of
        Err message ->
            Stop (fail yack message world)

        Ok ( False, checked ) ->
            case statement.command of
                If jump ->
                    Continue { conversation | next = jump.otherwise } checked

                _ ->
                    Continue { conversation | next = conversation.next + 1 } checked

        Ok ( True, checked ) ->
            case ( statement.command, conversation.menu ) of
                ( Choice choice, menu ) ->
                    if List.any (\shown -> shown.slot == choice.slot) menu then
                        -- Each slot shows its first choice.
                        Continue { conversation | next = conversation.next + 1 } checked

                    else
                        case callForString statement choice.text checked of
                            Ok ( text, called ) ->
                                Continue
                                    { conversation
                                        | next = conversation.next + 1
                                        , menu = menu ++ [ { slot = choice.slot, text = text, target = Yack.labelIndex yack choice.target, statement = conversation.next } ]
                                    }
                                    called

                            Err message ->
                                Stop (fail yack message checked)

                ( If _, _ ) ->
                    runCommand yack conversation statement statement.command (spendOnce yack conversation statement checked)

                ( Else _, _ ) ->
                    runCommand yack conversation statement statement.command checked

                ( _, _ :: _ ) ->
                    Stop (showMenu yack conversation checked)

                ( command, [] ) ->
                    runCommand yack conversation statement command (spendOnce yack conversation statement checked)


{-| Runs a statement that isn't a choice, once it has passed: with no
menu being built, or an `if` or an `else`.
-}
runCommand : Yack Value -> Conversation -> Statement Value -> Command Value -> World Game -> Step
runCommand yack conversation statement command world =
    let
        next =
            conversation.next + 1
    in
    case command of
        Label _ ->
            Continue { conversation | next = next } world

        Say _ ->
            Continue { conversation | waiting = Silence } world

        Goto target ->
            Continue { conversation | next = Yack.labelIndex yack target } world

        Parrot on ->
            Continue { conversation | next = next, parrot = on } world

        Choice _ ->
            Continue { conversation | next = next } world

        Code code ->
            -- It doesn't wait for earlier speech: DeloresDev starts code
            -- while a line is still playing (`design/Yack.md`, section 6).
            case Zak.startThread Engine.yackThreadsOwner code [] world of
                Ok ( thread, started ) ->
                    Continue { conversation | next = next, waiting = ThreadEnd thread } started

                Err error ->
                    Stop (fail yack (zakMessage error) world)

        Yack.Pause seconds ->
            Stop (save { conversation | next = next, waiting = Conversation.Pause seconds } world)

        WaitFor actor ->
            case Zak.call actor [] world of
                Ok ( value, called ) ->
                    case Shared.actorArg called value of
                        Ok id ->
                            Continue { conversation | next = next, waiting = ActorIdle id } called

                        Err _ ->
                            Stop (fail yack (atLine statement "`waitfor` needs an actor.") world)

                Err error ->
                    Stop (fail yack (zakMessage error) world)

        If _ ->
            Continue { conversation | next = next } world

        Else jump ->
            Continue { conversation | next = jump.endif } world


{-| Whether `statement` runs: its once flag isn't set yet, and each of its
conditions, called left to right, gives `true`. The first `false` stops
there, as TWP's `acceptConditions` does. A condition giving anything but
`true` or `false` is an error: Zak has no truthiness.
-}
passes : Yack Value -> Conversation -> Statement Value -> World Game -> Result String ( Bool, World Game )
passes yack conversation statement world =
    let
        spent =
            case statement.once of
                Just TempOnce ->
                    Set.member conversation.next conversation.tempOnce

                Just _ ->
                    Set.member (onceKey yack conversation statement (Zak.game world)) (Zak.game world).yackOnce

                Nothing ->
                    False
    in
    if spent then
        Ok ( False, world )

    else
        conditionsHold statement statement.conditions world


conditionsHold : Statement Value -> List Value -> World Game -> Result String ( Bool, World Game )
conditionsHold statement conditions world =
    case conditions of
        [] ->
            Ok ( True, world )

        condition :: rest ->
            case Zak.call condition [] world of
                Ok ( Bool True, called ) ->
                    conditionsHold statement rest called

                Ok ( Bool False, called ) ->
                    Ok ( False, called )

                Ok _ ->
                    Err (atLine statement "This condition isn't `true` or `false`.")

                Err error ->
                    Err (zakMessage error)


{-| Shows the menu: the player picks from it next (`choose`). Its
`[showonce]` and `[temponce]` choices are spent from now on.
-}
showMenu : Yack Value -> Conversation -> World Game -> World Game
showMenu yack conversation world =
    let
        shown =
            List.filterMap (\choice -> Array.get choice.statement yack.statements |> Maybe.map (Tuple.pair choice.statement)) conversation.menu
    in
    world
        |> (\w -> List.foldl (\( _, statement ) -> spend ShowOnce yack conversation statement) w shown)
        |> save
            { conversation
                | waiting = Pick
                , tempOnce =
                    shown
                        |> List.filter (\( _, statement ) -> statement.once == Just TempOnce)
                        |> List.map Tuple.first
                        |> Set.fromList
                        |> Set.union conversation.tempOnce
            }


{-| Spends a statement's `[once]`: when it runs, or, for a choice, when
it's picked (`choose`). TWP only spends a choice's (`CondStateVisitor`),
so there a `[once]` say line comes back every conversation.
-}
spendOnce : Yack Value -> Conversation -> Statement Value -> World Game -> World Game
spendOnce =
    spend Once


{-| Sets `statement`'s flag in `Game.yackOnce` if its once is `mode`.
-}
spend : Once -> Yack Value -> Conversation -> Statement Value -> World Game -> World Game
spend mode yack conversation statement world =
    if statement.once == Just mode then
        Zak.updateGame (\game -> { game | yackOnce = Set.insert (onceKey yack conversation statement game) game.yackOnce }) world

    else
        world


onceKey : Yack Value -> Conversation -> Statement Value -> Game -> OnceKey
onceKey yack conversation statement game =
    ( yack.name
    , Game.actor conversation.actor game |> Maybe.map .name |> Maybe.withDefault ""
    , ( statement.label, statement.position )
    )


{-| A say line: its speaker says its text, in the speaker's talk color,
as `Actor.say_line` does. It doesn't wait for the line to end.
-}
speak : Statement Value -> { actor : Value, text : Value } -> World Game -> Result String (World Game)
speak statement line world =
    Zak.call line.actor [] world
        |> Result.mapError zakMessage
        |> Result.andThen
            (\( speaker, called ) ->
                Shared.actorArg called speaker
                    |> Result.mapError (\_ -> atLine statement "The speaker isn't an actor.")
                    |> Result.andThen
                        (\id ->
                            callForString statement line.text called
                                |> Result.map (\( text, spoken ) -> say id text spoken)
                        )
            )


{-| Calls a text's function, for the string it gives back, or the error
`fail` logs.
-}
callForString : Statement Value -> Value -> World Game -> Result String ( String, World Game )
callForString statement function world =
    case Zak.call function [] world of
        Ok ( String text, called ) ->
            Ok ( text, called )

        Ok _ ->
            Err (atLine statement "This text isn't a string.")

        Err error ->
            Err (zakMessage error)


say : ActorId -> String -> World Game -> World Game
say id text world =
    case Game.actor id (Zak.game world) of
        Just actor ->
            Zak.updateGame (Game.updateActor id (Motor.say (Actor.talkColor world actor) text [])) world

        Nothing ->
            world


save : Conversation -> World Game -> World Game
save conversation =
    Zak.updateGame (\g -> { g | conversation = Just conversation })


{-| Logs `message`, which says where in the yack (`atLine`,
`zakMessage`), then ends the conversation.
-}
fail : Yack Value -> String -> World Game -> World Game
fail yack message world =
    world
        |> Zak.log LogError ("Yack error in " ++ yack.name ++ ".yack" ++ message)
        |> end


atLine : Statement Value -> String -> String
atLine statement message =
    " at line " ++ String.fromInt statement.line ++ ": " ++ message


zakMessage : Zak.Error -> String
zakMessage error =
    ": " ++ Zak.errorToString "" error


{-| Ends the conversation that's running, if one is: stops its threads,
and starts the game's `Game.on_yack_ended(actor, other)` as a thread of
the current scene, as `Game.on_entered_scene` is.
-}
end : World Game -> World Game
end world =
    let
        game =
            Zak.game world
    in
    case game.conversation of
        Just conversation ->
            world
                |> Zak.updateGame (\g -> { g | conversation = Nothing })
                |> Zak.stopThreads Engine.yackThreadsOwner
                |> Engine.startHandler (Engine.sceneThreadsOwner (Zipper.current game.scenes).id)
                    "Game"
                    "on_yack_ended"
                    (List.filterMap (\id -> Game.actor id game |> Maybe.andThen .zakBehavior) [ conversation.actor, conversation.other ])

        Nothing ->
            world
