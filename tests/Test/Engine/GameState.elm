module Test.Engine.GameState exposing (animationOf, directionOf, lines, logged, spoken, walkTarget)

{-| What a test world's game shows, read the way the tests compare it:
who is saying what, which way an actor faces, what it plays.
-}

import AltMath.Vector2 exposing (Vec2)
import Dict
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Direction exposing (Direction)
import Engine.Game as Game exposing (Game)
import Engine.Motor as Motor
import Zak exposing (Effect(..), LogLevel, World)


{-| Who is saying what in the game, by actor id.
-}
lines : World Game -> List ( ActorId, String )
lines world =
    (Zak.game world).actors
        |> Dict.values
        |> List.filterMap (\actor -> Actor.characterData actor |> Maybe.andThen Motor.sayLine |> Maybe.map (\line -> ( actor.id, line.text )))


{-| Where the actor with this id is walking to in the game (the last point
of its route, `Motor.walkRoute`), or `Nothing` when it isn't walking.
-}
walkTarget : ActorId -> World Game -> Maybe Vec2
walkTarget id world =
    Game.findActor id (Zak.game world) |> Maybe.andThen Actor.characterData |> Maybe.andThen (Motor.walkRoute >> List.reverse >> List.head)


{-| Which way the actor with this id faces in the game.
-}
directionOf : ActorId -> World Game -> Maybe Direction
directionOf id world =
    Game.findActor id (Zak.game world) |> Maybe.andThen Actor.characterData |> Maybe.map .direction


{-| The animation the actor with this id plays in the game.
-}
animationOf : ActorId -> World Game -> Maybe String
animationOf id world =
    Game.findActor id (Zak.game world) |> Maybe.andThen Actor.appearance |> Maybe.andThen .animation |> Maybe.map .name


{-| Every line the actor says, in order: what it says now, then each queued
one, its motor run on through each line's time (`Motor.lineDuration`).
-}
spoken : Actor -> List String
spoken actor =
    case Actor.characterData actor |> Maybe.andThen Motor.sayLine of
        Just line ->
            line.text :: spoken (actor |> Actor.updateMotors (Motor.lineDuration line.text) |> Tuple.second |> Actor.updateMotors 0 |> Tuple.second)

        Nothing ->
            []


{-| What the scripts logged at `level`, in order, a script's error
included (`Callback.run` logs it as an error).
-}
logged : LogLevel -> World game -> List String
logged level world =
    Zak.takeEffects world
        |> Tuple.first
        |> List.filterMap
            (\effect ->
                case effect of
                    Log at message ->
                        if at == level then
                            Just message

                        else
                            Nothing

                    Effect _ _ ->
                        Nothing
            )
