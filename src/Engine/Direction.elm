module Engine.Direction exposing
    ( Direction(..)
    , codec
    , directions
    , name
    , opposite
    , toInt
    )

import Codec exposing (Codec)


type Direction
    = Right
    | Left
    | Front
    | Back


toInt : Direction -> Int
toInt direction =
    case direction of
        Front ->
            1

        Right ->
            2

        Back ->
            3

        Left ->
            4


name : Direction -> String
name direction =
    case direction of
        Front ->
            "Front"

        Right ->
            "Right"

        Back ->
            "Back"

        Left ->
            "Left"


opposite : Direction -> Direction
opposite direction =
    case direction of
        Front ->
            Back

        Right ->
            Left

        Back ->
            Front

        Left ->
            Right


directions =
    [ Front, Right, Back, Left ]


codec : Codec Direction
codec =
    Codec.enum Codec.string
        [ ( "Front", Front )
        , ( "Right", Right )
        , ( "Back", Back )
        , ( "Left", Left )
        ]
