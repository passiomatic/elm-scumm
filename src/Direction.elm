module Direction exposing (Direction(..), name, opposite, toVec2)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)


type Direction
    = North
    | East
    | South
    | West


toVec2 : Direction -> Vec2
toVec2 direction =
    case direction of
        North ->
            vec2 0 -1

        East ->
            vec2 1 0

        South ->
            vec2 0 1

        West ->
            vec2 -1 0


name : Direction -> String
name direction =
    case direction of
        North ->
            "North"

        East ->
            "East"

        South ->
            "South"

        West ->
            "West"


opposite : Direction -> Direction
opposite direction =
    case direction of
        North ->
            South

        East ->
            West

        South ->
            North

        West ->
            East
