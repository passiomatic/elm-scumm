module Direction exposing (Direction(..), name, opposite, toInt, codec)

-- import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Codec exposing (Codec, Error, Value)

type Direction
    = North
    | East
    | South
    | West


toInt : Direction -> Int
toInt direction =
    case direction of
        North ->
            1

        East ->
            2

        South ->
            3

        West ->
            4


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

codec : Codec Direction
codec =
    Codec.enum Codec.string
        [ ( "North", North )
        , ( "East", East )
        , ( "South", South )
        , ( "West", West )
        ]

