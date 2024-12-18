module Direction exposing
    ( Direction(..)
    , codec
    , directions
    , name
    , opposite
    , toInt
    )

import Codec exposing (Codec)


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


directions =
    [ North, East, South, West ]


codec : Codec Direction
codec =
    Codec.enum Codec.string
        [ ( "North", North )
        , ( "East", East )
        , ( "South", South )
        , ( "West", West )
        ]
