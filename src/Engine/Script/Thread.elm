module Engine.Script.Thread exposing (natives)

{-| What the engine adds to Zak's own `Thread`, next to `Thread.wait_for`:
waits on what only the engine knows. What waits is the thread, not the
actor, so they're `Thread.*`.
-}

import Engine.Actor as Actor exposing (Actor)
import Engine.Motor as Motor
import Engine.Script as Script exposing (Game)
import Zak exposing (Problem(..))


natives : List ( String, Zak.Native Game )
natives =
    [ ( "Thread"
      , Zak.nativeTable
            [ ( "wait_while_walking", waitWhile Motor.isWalking )
            , ( "wait_while_talking", waitWhile Motor.isTalking )
            , ( "wait_while_animating", waitWhile Actor.isAnimating )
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
    Zak.nativeWaitingFunction
        (\args world ->
            case args of
                [ actor ] ->
                    Script.actorArg world actor
                        |> Result.map
                            (\id ->
                                ( \w ->
                                    Script.actor id (Zak.game w)
                                        |> Maybe.map isBusy
                                        |> Maybe.withDefault False
                                , world
                                )
                            )

                _ ->
                    Err (WrongArgCount { expected = 1, got = List.length args })
        )
