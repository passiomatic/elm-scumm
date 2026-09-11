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


{-| Matches the old `Direction` module's own numbering
(`North=1,East=2,South=3,West=4`) under this type's constructor names,
so `Sprite.indexFromVector`/`Artwork.Hero.heroSprites`'s hardcoded
sprite-`Zipper` keys and `SaveGame.applyState`'s sprite-restore logic
keep working unchanged now that this is the only `Direction` type left.
-}
toInt : Direction -> Int
toInt direction =
    case direction of
        Back ->
            1

        Right ->
            2

        Front ->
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
