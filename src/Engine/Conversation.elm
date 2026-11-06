module Engine.Conversation exposing
    ( Conversations, Choice, OnceKey, Host
    , init, isRunning, menu, onceFlags, restoreOnceFlags
    , start, stop, update, choose
    , yackThreadsOwner
    )

{-| The game's conversations (`Game.conversations`): the compiled yacks
(`Engine.Yack.Script`), the one running, and the `[once]` flags, with the
runtime that plays them, DeloresDev's `startYack`/`endYack`/`yackChoice`
(`design/Yack.md`, "The runtime"). `Engine.Natives.Yack` gives scripts
`Yack.start` and `Yack.stop`; `Main` runs the conversation every frame
(`update`) and passes on the player's pick (`choose`).

A conversation runs statement after statement, every frame, until one
has to wait (`Waiting`). It works on any `World game`: what it needs from
the game comes through a `Host` (`Game.conversationHost`).

A code block runs as a thread of `yackThreadsOwner`, which the
conversation waits for. One that fails after its first wait is dropped
by `Zak.tick`, whose error has the `.yack` line but not the file (a
thread error carries no file), and the conversation carries on as if it
had ended: telling the two apart needs `Zak` to say which thread
failed.

@docs Conversations, Choice, OnceKey, Host
@docs init, isRunning, menu, onceFlags, restoreOnceFlags
@docs start, stop, update, choose
@docs yackThreadsOwner

-}

import Array
import Dict exposing (Dict)
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Callback as Callback
import Engine.Motor as Motor
import Engine.Scene as Scene exposing (SceneId)
import Engine.Yack.Script as Script exposing (Once(..), Statement, Yack)
import List.Extra
import Set exposing (Set)
import Zak exposing (LogLevel(..), Problem(..), Value(..), World)


{-| The most steps (`step`: a statement, or a wait that's over) a
conversation takes in one frame, so a loop of gotos with nothing in it to
wait on stops with an error, not a hang.
-}
maxStepsPerFrame : Int
maxStepsPerFrame =
    1000



-- TYPES


{-| The game's conversations: the yacks it has, compiled, by name; the
one running, if any; and the `[once]` and `[showonce]` flags set so far,
which outlive a conversation.
-}
type Conversations
    = Conversations
        { yacks : Dict String (Yack Value)
        , running : Maybe Conversation
        , once : Set OnceKey
        }


{-| A conversation, as far as it got.

  - `yack`: the yack it runs.
  - `actor`: DeloresDev's actor1, the player's side. It says the picked
    choice while `parrot` is on.
  - `other`: DeloresDev's actor2, for the start and end handlers.
  - `next`: the index of the statement to run next, in the yack's
    `statements`. A label is a statement too, so this is all the
    position there is.
  - `menu`: the choices collected so far, in source order, at most one
    per slot. Shown when the runner reaches a label or the end of the
    file.
  - `parrot`: whether the player says the picked choice before the
    jump (`parrot on|off`). On by default, as in TWP.
  - `tempOnce`: the `[temponce]` choices already shown, by statement
    index. They last one conversation, so they live here; the `[once]`
    and `[showonce]` flags outlive it, in `Conversations`.
  - `waiting`: what the runner is waiting for before it carries on.

-}
type alias Conversation =
    { yack : Yack Value
    , actor : ActorId
    , other : ActorId
    , next : Int
    , menu : List Choice
    , parrot : Bool
    , tempOnce : Set Int
    , waiting : Waiting
    }


{-| A choice in the menu: its `slot` (1 to 9, the number key that picks
it), its `text` (already evaluated, as shown), the statement index it
jumps to (one past the last statement for `-> exit`), and its own
statement index, for its once flag.
-}
type alias Choice =
    { slot : Int
    , text : String
    , target : Int
    , statement : Int
    }


{-| A `[once]` or `[showonce]` flag that's set: the yack's name, the name
of the actor it's set for (the player's side), and where the statement
is: its label and its position there (`Engine.Yack.Script.Statement`), so
editing a yack only moves the flags of the label edited.
-}
type alias OnceKey =
    ( String, String, ( String, Int ) )


{-| What the runner waits for:

  - `Ready`: nothing; it runs statements this frame.
  - `Silence`: a statement whose conditions held, until no one is
    talking (`waitsForSilence`): a say line, a pause, or the first
    choice of a menu. It runs after the wait: a say's speaker and text
    are evaluated then, not before.
  - `ThreadEnd`: a thread (`Zak.startThread`) until it ends: a code
    block, or `Game.on_yack_started`.
  - `Pause`: the seconds left of a `pause`.
  - `ActorIdle`: a `waitfor`, until the actor stops walking and talking.
  - `Pick`: the menu is showing, until the player picks a choice.

-}
type Waiting
    = Ready
    | Silence
    | ThreadEnd Value
    | Pause Float
    | ActorIdle ActorId
    | Pick


{-| What a conversation needs from the game it runs in: where its
`Conversations` are (`get`, `set`), the actors, to hear who's talking and
make one say a line (`actors`, `updateActor`), at the game's text speed
(`textSpeed`), and the current scene, whose thread `Game.on_yack_ended`
runs as (`sceneId`).
`Game.conversationHost` is the one for `Engine.Game`.
-}
type alias Host game =
    { get : game -> Conversations
    , set : Conversations -> game -> game
    , actors : game -> Dict ActorId Actor
    , updateActor : ActorId -> (Actor -> Actor) -> game -> game
    , sceneId : game -> SceneId
    , textSpeed : game -> Float
    }



-- STATE


{-| The game's conversations at boot: these compiled yacks, by name, none
running, no flag set.
-}
init : Dict String (Yack Value) -> Conversations
init yacks =
    Conversations { yacks = yacks, running = Nothing, once = Set.empty }


{-| Whether a conversation is running.
-}
isRunning : Conversations -> Bool
isRunning (Conversations conversations) =
    conversations.running /= Nothing


{-| The menu, while the player is to pick from it, and the actor who
picks, the player's side.
-}
menu : Conversations -> Maybe { actor : ActorId, choices : List Choice }
menu (Conversations conversations) =
    conversations.running
        |> Maybe.andThen
            (\conversation ->
                if conversation.waiting == Pick then
                    Just { actor = conversation.actor, choices = conversation.menu }

                else
                    Nothing
            )


{-| The `[once]` and `[showonce]` flags set so far.
-}
onceFlags : Conversations -> Set OnceKey
onceFlags (Conversations conversations) =
    conversations.once


{-| The `[once]` and `[showonce]` flags of a saved game
(`Engine.SaveGame`), set in place of these: the boot's, which are none. A
flag whose yack, or label, the game no longer has is dropped, with one
warning for each yack and label gone. The statements before a yack's
first label are under the label `""`, which every yack has.
-}
restoreOnceFlags : Set OnceKey -> Conversations -> ( Conversations, List String )
restoreOnceFlags saved (Conversations conversations) =
    let
        problem ( yackName, _, ( label, _ ) ) =
            case Dict.get yackName conversations.yacks of
                Nothing ->
                    Just ("the game has no yack " ++ yackName)

                Just yack ->
                    if label == "" || Dict.member label yack.labels then
                        Nothing

                    else
                        Just (yackName ++ " has no label " ++ label)

        ( kept, dropped ) =
            Set.partition (\key -> problem key == Nothing) saved
    in
    ( Conversations { conversations | once = kept }
    , dropped |> Set.toList |> List.filterMap problem |> Set.fromList |> Set.toList
    )



-- STARTING AND STOPPING


{-| A conversation (`Yack.start`): its `Game.on_yack_started` handler and
what that starts. Ending the conversation stops them.
-}
yackThreadsOwner : Zak.ThreadOwner
yackThreadsOwner =
    "yack"


{-| Starts the yack named `yack` between `actor`, the player's side, and
`other`, from `label`. It doesn't wait: the caller waits with
`Thread.wait_while_yacking()`.

The game's `Game.on_yack_started(actor, other)` runs first, as a thread
of `yackThreadsOwner`, and the conversation waits for it, so the
actors are done turning to each other before the first line. An error
before its first wait is `start`'s. Starting a conversation while one is
running is an error, as a cutscene inside a cutscene would be.

-}
start : Host game -> { actor : ActorId, other : ActorId, yack : String, label : String } -> World game -> Result Problem (World game)
start host args world =
    let
        game =
            Zak.game world

        (Conversations conversations) =
            host.get game
    in
    if conversations.running /= Nothing then
        Err (Problem "a conversation is already running")

    else
        case Dict.get args.yack conversations.yacks of
            Nothing ->
                Err (Problem ("there's no yack named " ++ args.yack))

            Just yack ->
                case Dict.get args.label yack.labels of
                    Nothing ->
                        Err (Problem (args.yack ++ " has no label named " ++ args.label))

                    Just next ->
                        startedHandler (actorTables host game [ args.actor, args.other ]) world
                            |> Result.map
                                (\( waiting, started ) ->
                                    save host
                                        { yack = yack
                                        , actor = args.actor
                                        , other = args.other
                                        , next = next
                                        , menu = []
                                        , parrot = True
                                        , tempOnce = Set.empty
                                        , waiting = waiting
                                        }
                                        started
                                )


{-| Starts `Game.on_yack_started(actor, other)`, if the game set one, and
what the conversation waits for: its thread, or nothing.
-}
startedHandler : List Value -> World game -> Result Problem ( Waiting, World game )
startedHandler args world =
    case Callback.find (Callback.Game "on_yack_started") world of
        Just handler ->
            Zak.startThread yackThreadsOwner handler args world
                |> Result.map (Tuple.mapFirst ThreadEnd)
                |> Result.mapError Zak.errorProblem

        Nothing ->
            Ok ( Ready, world )


{-| Ends the conversation that's running, if one is: stops its threads,
and starts the game's `Game.on_yack_ended(actor, other)` as a thread of
the current scene, as `Game.on_entered_scene` is.
-}
stop : Host game -> World game -> World game
stop host world =
    let
        game =
            Zak.game world

        (Conversations conversations) =
            host.get game
    in
    case conversations.running of
        Just conversation ->
            world
                |> Zak.updateGame (host.set (Conversations { conversations | running = Nothing }))
                |> Zak.stopThreads yackThreadsOwner
                |> Callback.run (Scene.sceneThreadsOwner (host.sceneId game))
                    (Callback.Game "on_yack_ended")
                    (actorTables host game [ conversation.actor, conversation.other ])

        Nothing ->
            world


{-| The Zak tables of the actors with these ids, the handlers' arguments.
-}
actorTables : Host game -> game -> List ActorId -> List Value
actorTables host game ids =
    List.filterMap (\id -> Dict.get id (host.actors game) |> Maybe.andThen .zakBehavior) ids



-- RUNNING


{-| Runs the conversation, if one is running, until it has to wait or
ends. Every frame, after the threads have run, so it sees a thread that
ended this frame, and a `Yack.start` a script just called.
-}
update : Host game -> Float -> World game -> World game
update host dt world =
    case running host world of
        Just conversation ->
            run host dt maxStepsPerFrame conversation world

        Nothing ->
            world


{-| The player picks the choice in `slot` (keys 1 to 9, or a click): its
`[once]` is spent, the player says it, if `parrot` is on, and the
conversation jumps to its label. Nothing happens while no menu is
showing, or for a slot it doesn't have.
-}
choose : Host game -> Int -> World game -> World game
choose host slot world =
    case running host world of
        Just conversation ->
            case ( conversation.waiting, List.Extra.find (\choice -> choice.slot == slot) conversation.menu ) of
                ( Pick, Just choice ) ->
                    (case Array.get choice.statement conversation.yack.statements of
                        Just statement ->
                            spendOnce host conversation statement world

                        Nothing ->
                            world
                    )
                        |> (if conversation.parrot then
                                say host conversation.actor choice.text

                            else
                                identity
                           )
                        |> save host { conversation | menu = [], next = choice.target, waiting = Ready }

                _ ->
                    world

        Nothing ->
            world


running : Host game -> World game -> Maybe Conversation
running host world =
    let
        (Conversations conversations) =
            host.get (Zak.game world)
    in
    conversations.running


{-| What one statement leaves the runner with: carry on, at the
conversation as it now is, or stop for this frame (waiting, ended or
failed).
-}
type Step game
    = Continue Conversation (World game)
    | Stop (World game)


{-| Runs the conversation step after step, until one stops it, at most
`steps` of them. It only calls itself, so a long run doesn't grow the
stack.
-}
run : Host game -> Float -> Int -> Conversation -> World game -> World game
run host dt steps conversation world =
    if steps <= 0 then
        fail host conversation (": it took " ++ String.fromInt maxStepsPerFrame ++ " steps in one frame. Is there a loop with no say line or menu in it?") world

    else
        case step host dt conversation world of
            Continue next stepped ->
                run host dt (steps - 1) next stepped

            Stop stopped ->
                stopped


step : Host game -> Float -> Conversation -> World game -> Step game
step host dt conversation world =
    case conversation.waiting of
        Pick ->
            Stop (save host conversation world)

        Pause left ->
            -- A pause counts from the frame after it starts, as
            -- `Thread.wait_for` does.
            if left - dt > 0 then
                Stop (save host { conversation | waiting = Pause (left - dt) } world)

            else
                Continue { conversation | waiting = Ready } world

        ActorIdle id ->
            case Dict.get id (host.actors (Zak.game world)) of
                Just actor ->
                    if Actor.isWalking actor || Actor.isTalking actor then
                        Stop (save host conversation world)

                    else
                        Continue { conversation | waiting = Ready } world

                Nothing ->
                    Continue { conversation | waiting = Ready } world

        ThreadEnd thread ->
            if Zak.isThreadRunning thread world then
                Stop (save host conversation world)

            else
                Continue { conversation | waiting = Ready } world

        Silence ->
            if List.any Actor.isTalking (Dict.values (host.actors (Zak.game world))) then
                Stop (save host conversation world)

            else
                case Array.get conversation.next conversation.yack.statements of
                    Just statement ->
                        runPassed host { conversation | waiting = Ready } statement world

                    Nothing ->
                        Continue { conversation | waiting = Ready } world

        Ready ->
            case Array.get conversation.next conversation.yack.statements of
                Just statement ->
                    runStatement host conversation statement world

                Nothing ->
                    -- Off the end, or `-> exit`.
                    if List.isEmpty conversation.menu then
                        Stop (stop host world)

                    else
                        Stop (showMenu host conversation world)


{-| Runs the statement at `conversation.next`, if it passes (`passes`),
once no one is talking if it waits for that (`waitsForSilence`).
-}
runStatement : Host game -> Conversation -> Statement Value -> World game -> Step game
runStatement host conversation statement world =
    case passes host conversation statement world of
        Err message ->
            Stop (fail host conversation message world)

        Ok ( False, checked ) ->
            case statement.command of
                Script.If jump ->
                    Continue { conversation | next = jump.otherwise } checked

                _ ->
                    Continue { conversation | next = conversation.next + 1 } checked

        Ok ( True, checked ) ->
            if waitsForSilence conversation statement then
                Continue { conversation | waiting = Silence } checked

            else
                runPassed host conversation statement checked


{-| Whether a statement that passed waits until no one is talking before
it runs: a say line, a pause, and the first choice of a menu, so the
line before them is over, as in DeloresDev. Code and jumps don't wait:
DeloresDev starts code while a line is still playing (`design/Yack.md`,
section 6).
-}
waitsForSilence : Conversation -> Statement Value -> Bool
waitsForSilence conversation statement =
    case statement.command of
        Script.Say _ ->
            True

        Script.Pause _ ->
            True

        Script.Choice _ ->
            List.isEmpty conversation.menu

        _ ->
            False


{-| Runs a statement that passed. A choice adds itself to the menu; an
`if` or an `else` jumps or carries on, menu or not; anything else shows
the menu if there is one, as a label does, instead of running.
-}
runPassed : Host game -> Conversation -> Statement Value -> World game -> Step game
runPassed host conversation statement world =
    case ( statement.command, conversation.menu ) of
        ( Script.Choice choice, shown ) ->
            if List.any (\other -> other.slot == choice.slot) shown then
                -- Each slot shows its first choice.
                Continue { conversation | next = conversation.next + 1 } world

            else
                case callForString statement choice.text world of
                    Ok ( text, called ) ->
                        Continue
                            { conversation
                                | next = conversation.next + 1
                                , menu = shown ++ [ { slot = choice.slot, text = text, target = Script.labelIndex conversation.yack choice.target, statement = conversation.next } ]
                            }
                            called

                    Err message ->
                        Stop (fail host conversation message world)

        ( Script.If _, _ ) ->
            runCommand host conversation statement statement.command (spendOnce host conversation statement world)

        ( Script.Else _, _ ) ->
            runCommand host conversation statement statement.command world

        ( _, _ :: _ ) ->
            Stop (showMenu host conversation world)

        ( command, [] ) ->
            runCommand host conversation statement command (spendOnce host conversation statement world)


{-| Runs a statement that isn't a choice, once it has passed: with no
menu being built, or an `if` or an `else`.
-}
runCommand : Host game -> Conversation -> Statement Value -> Script.Command Value -> World game -> Step game
runCommand host conversation statement command world =
    let
        next =
            conversation.next + 1
    in
    case command of
        Script.Label _ ->
            Continue { conversation | next = next } world

        Script.Say line ->
            case speak host statement line world of
                Ok spoken ->
                    Continue { conversation | next = next } spoken

                Err message ->
                    Stop (fail host conversation message world)

        Script.Goto target ->
            Continue { conversation | next = Script.labelIndex conversation.yack target } world

        Script.Parrot on ->
            Continue { conversation | next = next, parrot = on } world

        Script.Choice _ ->
            Continue { conversation | next = next } world

        Script.Code code ->
            -- It doesn't wait for earlier speech: DeloresDev starts code
            -- while a line is still playing (`design/Yack.md`, section 6).
            case Zak.startThread yackThreadsOwner code [] world of
                Ok ( thread, started ) ->
                    Continue { conversation | next = next, waiting = ThreadEnd thread } started

                Err error ->
                    Stop (fail host conversation (zakMessage error) world)

        Script.Pause seconds ->
            Stop (save host { conversation | next = next, waiting = Pause seconds } world)

        Script.WaitFor actor ->
            case Zak.call actor [] world of
                Ok ( value, called ) ->
                    case Actor.idOf called value of
                        Just id ->
                            Continue { conversation | next = next, waiting = ActorIdle id } called

                        Nothing ->
                            Stop (fail host conversation (atLine statement "`waitfor` needs an actor.") world)

                Err error ->
                    Stop (fail host conversation (zakMessage error) world)

        Script.If _ ->
            Continue { conversation | next = next } world

        Script.Else jump ->
            Continue { conversation | next = jump.endif } world


{-| Whether `statement` runs: its once flag isn't set yet, and each of its
conditions, called left to right, gives `true`. The first `false` stops
there, as TWP's `acceptConditions` does. A condition giving anything but
`true` or `false` is an error: Zak has no truthiness.
-}
passes : Host game -> Conversation -> Statement Value -> World game -> Result String ( Bool, World game )
passes host conversation statement world =
    let
        spent =
            case statement.once of
                Just TempOnce ->
                    Set.member conversation.next conversation.tempOnce

                Just _ ->
                    Set.member (onceKey host conversation statement (Zak.game world)) (onceFlags (host.get (Zak.game world)))

                Nothing ->
                    False
    in
    if spent then
        Ok ( False, world )

    else
        conditionsHold statement statement.conditions world


conditionsHold : Statement Value -> List Value -> World game -> Result String ( Bool, World game )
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
showMenu : Host game -> Conversation -> World game -> World game
showMenu host conversation world =
    let
        shown =
            List.filterMap (\choice -> Array.get choice.statement conversation.yack.statements |> Maybe.map (Tuple.pair choice.statement)) conversation.menu
    in
    world
        |> (\w -> List.foldl (\( _, statement ) -> spend ShowOnce host conversation statement) w shown)
        |> save host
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
spendOnce : Host game -> Conversation -> Statement Value -> World game -> World game
spendOnce =
    spend Once


{-| Sets `statement`'s flag if its once is `mode`.
-}
spend : Once -> Host game -> Conversation -> Statement Value -> World game -> World game
spend mode host conversation statement world =
    if statement.once == Just mode then
        Zak.updateGame
            (\game ->
                let
                    (Conversations conversations) =
                        host.get game
                in
                host.set (Conversations { conversations | once = Set.insert (onceKey host conversation statement game) conversations.once }) game
            )
            world

    else
        world


onceKey : Host game -> Conversation -> Statement Value -> game -> OnceKey
onceKey host conversation statement game =
    ( conversation.yack.name
    , Dict.get conversation.actor (host.actors game) |> Maybe.map .name |> Maybe.withDefault ""
    , ( statement.label, statement.position )
    )


{-| A say line: its speaker says its text, in the speaker's talk color,
as `Actor.say_line` does. It doesn't wait for the line to end.
-}
speak : Host game -> Statement Value -> { actor : Value, text : Value } -> World game -> Result String (World game)
speak host statement line world =
    Zak.call line.actor [] world
        |> Result.mapError zakMessage
        |> Result.andThen
            (\( speaker, called ) ->
                Actor.idOf called speaker
                    |> Result.fromMaybe (atLine statement "The speaker isn't an actor.")
                    |> Result.andThen
                        (\id ->
                            callForString statement line.text called
                                |> Result.map (\( text, spoken ) -> say host id text spoken)
                        )
            )


{-| Calls a text's function, for the string it gives back, or the error
`fail` logs.
-}
callForString : Statement Value -> Value -> World game -> Result String ( String, World game )
callForString statement function world =
    case Zak.call function [] world of
        Ok ( String text, called ) ->
            Ok ( text, called )

        Ok _ ->
            Err (atLine statement "This text isn't a string.")

        Err error ->
            Err (zakMessage error)


say : Host game -> ActorId -> String -> World game -> World game
say host id text world =
    case Dict.get id (host.actors (Zak.game world)) of
        Just actor ->
            Zak.updateGame (host.updateActor id (Actor.updateCharacter (Motor.say (Actor.talkColor world actor) (host.textSpeed (Zak.game world)) text []))) world

        Nothing ->
            world


save : Host game -> Conversation -> World game -> World game
save host conversation =
    Zak.updateGame
        (\game ->
            let
                (Conversations conversations) =
                    host.get game
            in
            host.set (Conversations { conversations | running = Just conversation }) game
        )


{-| Logs `message`, which says where in the yack (`atLine`,
`zakMessage`), then ends the conversation.
-}
fail : Host game -> Conversation -> String -> World game -> World game
fail host conversation message world =
    world
        |> Zak.log LogError ("Yack error in " ++ conversation.yack.name ++ ".yack" ++ message)
        |> stop host


atLine : Statement Value -> String -> String
atLine statement message =
    " at line " ++ String.fromInt statement.line ++ ": " ++ message


zakMessage : Zak.Error -> String
zakMessage error =
    ": " ++ Zak.errorToString "" error
