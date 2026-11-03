module Engine.Natives.Thread exposing (natives)

{-| What the engine adds to Zak's own `Thread`, next to `Thread.wait_for`:
waits on what only the engine knows, and `Thread.with_input_off`. What
waits is the thread, not the actor or the conversation, so they're
`Thread.*`.
-}

import Dict
import Engine.Actor as Actor exposing (Actor)
import Engine.Conversation as Conversation
import Engine.Game as Game exposing (Game)
import Engine.Motor as Motor
import Engine.Natives.Shared as Shared
import Zak exposing (Problem(..), Value(..), World)


natives : List ( String, Zak.Native Game )
natives =
    [ ( "Thread"
      , Zak.nativeTable
            [ ( "wait_while_walking", waitWhile Motor.isWalking )
            , ( "wait_while_talking", Zak.nativeWaitingFunction waitWhileTalking )
            , ( "wait_while_animating", waitWhile Actor.isAnimating )
            , ( "wait_while_yacking", Zak.nativeWaitingFunction waitWhileYacking )
            , ( "with_input_off", Zak.nativeWaitingFunction withInputOff )
            ]
      )
    ]


{-| `Thread.wait_while_walking(actor)`, `wait_while_talking(actor)` and
`wait_while_animating(actor)`, DeloresDev's `breakwhilewalking`,
`breakwhiletalking` and `breakwhileanimating`: the calling thread waits
while the actor in the game is walking, talking, or playing an animation,
as TWP's `breakwhile*` wait on the engine's own state (`ActorWalking`,
`ActorTalking`, `isAnimating`, `syslib.cpp`). First checked on the next
frame, after the effects queued before it have been applied, so a
`walk_to` just before is already under way. An actor the game doesn't
have ends the wait.
-}
waitWhile : (Actor -> Bool) -> Zak.Native Game
waitWhile isBusy =
    Zak.nativeWaitingFunction (waitWhileActor isBusy)


waitWhileActor : (Actor -> Bool) -> List Value -> World Game -> Result Problem ( World Game -> Bool, World Game )
waitWhileActor isBusy args world =
    case args of
        [ actor ] ->
            Shared.actorArg world actor
                |> Result.map
                    (\id ->
                        ( \w ->
                            Game.findActor id (Zak.game w)
                                |> Maybe.map isBusy
                                |> Maybe.withDefault False
                        , world
                        )
                    )

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Thread.wait_while_talking(actor)`, as the waits above, and
`Thread.wait_while_talking()`, DeloresDev's `breakwhiletalking()`: with no
actor (or `nil`), the calling thread waits while anyone in the game is
talking, as TWP's `SomeoneTalking` (`genlib.cpp`).
-}
waitWhileTalking : List Value -> World Game -> Result Problem ( World Game -> Bool, World Game )
waitWhileTalking args world =
    let
        someoneTalking w =
            List.any Motor.isTalking (Dict.values (Zak.game w).actors)
    in
    case args of
        [] ->
            Ok ( someoneTalking, world )

        [ Nil ] ->
            Ok ( someoneTalking, world )

        _ ->
            waitWhileActor Motor.isTalking args world


{-| `Thread.wait_while_yacking()`, DeloresDev's `breakwhileyacking()`: the
calling thread waits while a conversation is running (`Yack.start`), as
the waits above do, from the next frame.
-}
waitWhileYacking : List Value -> World Game -> Result Problem ( World Game -> Bool, World Game )
waitWhileYacking args world =
    case args of
        [] ->
            Ok ( \w -> Conversation.isRunning (Zak.game w).conversations, world )

        _ ->
            Err (WrongArgCount { expected = 0, got = List.length args })


{-| `Thread.with_input_off(body)`, DeloresDev's `inputOff(code)`
(`SystemHelpers.dinky:738-748`): turns the player's input off, runs
`body`, and turns it back on, for a short sequence the player mustn't
interrupt (the Alleyway valve). It can't be skipped. The caller waits for
`body` to end, so it has to be a thread, as every script entry point is.

`body` runs as a thread of `Game.inputOffThreadsOwner`, and input is off
while that owner has threads (`Game.input`): the threads `body`
starts keep it off too. The caller waits for `body`'s own thread, as
`breakwhilerunning(startthread(code))` does, rather than for the owner to
have no threads: a nested block would otherwise wait for the outer one,
which is waiting for it. As with any wait, the caller carries on a frame
after `body` ends at the earliest; input is back on as soon as it does.
An error in `body` before its first wait is the caller's.

-}
withInputOff : List Value -> World Game -> Result Problem ( World Game -> Bool, World Game )
withInputOff args world =
    case args of
        [ body ] ->
            Zak.startThread Game.inputOffThreadsOwner body [] world
                |> Result.map (\( id, started ) -> ( Zak.isThreadRunning id, started ))
                |> Result.mapError Zak.errorProblem

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })
