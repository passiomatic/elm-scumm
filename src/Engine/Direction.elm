module Engine.Direction exposing
    ( Direction(..)
    , codec
    , directions
    , fromString
    , name
    , opposite
    )

import Codec exposing (Codec)


type Direction
    = Right
    | Left
    | Front
    | Back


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


{-| The inverse of `name` -- the real, reusable bridge a Zak script needs
to *name* a direction the same way this engine already represents
`Direction` everywhere else (`codec`'s own JSON vocabulary), rather than
each Zak-facing native inventing its own string convention. `Nothing` for
anything that isn't one of the four real names, matching this project's
established "structural presence, no crash" precedent for a native's own
validation to turn into a real `TypeError` (see `Engine.Natives.Actor`'s `face`)
rather than silently accepting garbage. `fromString (name d) == Just d`
for every `d` in `directions` -- a real, tested round-trip property, not
just an implementation detail.
-}
fromString : String -> Maybe Direction
fromString value =
    case value of
        "Front" ->
            Just Front

        "Right" ->
            Just Right

        "Back" ->
            Just Back

        "Left" ->
            Just Left

        _ ->
            Nothing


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
