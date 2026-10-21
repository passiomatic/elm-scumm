module Test.Engine.GameState exposing (animationOf, directionOf, lines, spoken)

{-| What a test world's game shows, read the way the tests compare it:
who is saying what, which way an actor faces, what it plays.
-}

import Dict
import Engine exposing (ActorId)
import Engine.Actor exposing (Actor)
import Engine.Direction exposing (Direction)
import Engine.Motor as Motor
import Engine.Script as Script exposing (Game)
import Zak exposing (World)


{-| Who is saying what in the game, by actor id.
-}
lines : World Game -> List ( ActorId, String )
lines world =
    (Zak.game world).actors
        |> Dict.values
        |> List.filterMap (\actor -> Motor.sayLine actor |> Maybe.map (\line -> ( actor.id, line.text )))


{-| Which way the actor with this id faces in the game.
-}
directionOf : ActorId -> World Game -> Maybe Direction
directionOf id world =
    Script.actor id (Zak.game world) |> Maybe.map .direction


{-| The animation the actor with this id plays in the game.
-}
animationOf : ActorId -> World Game -> Maybe String
animationOf id world =
    Script.actor id (Zak.game world) |> Maybe.andThen .animation |> Maybe.map .name


{-| Every line the actor says, in order: what it says now, then each queued
one, its motor run on through each line's time (`Motor.lineDuration`).
-}
spoken : Actor -> List String
spoken actor =
    case Motor.sayLine actor of
        Just line ->
            line.text :: spoken (actor |> Motor.update (Motor.lineDuration line.text) |> Tuple.second |> Motor.update 0 |> Tuple.second)

        Nothing ->
            []
