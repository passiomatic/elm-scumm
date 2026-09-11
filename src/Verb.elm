module Verb exposing (codec, line, verbs, name, zakField)

import Codec exposing (Codec, Error, Value)
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId, Verb(..))

verbs =
    [ Close
    , Look
    , PickUp
    , Open
    , Talk
    , Use
    , Walk
    ]


line : Verb -> Dict ActorId Actor -> String
line verb actors =
    case verb of
        Look ->
            "Look at"

        Walk ->
            "Walk to"

        Use ->
            "Use"

        UseWith otherId ->
            case Dict.get otherId actors of
                Just other ->
                    "Use " ++ other.name ++ " with"

                Nothing ->
                    "Use *actor-not-found* with"
        Talk ->
            "Talk to"

        PickUp ->
            "Pick up"

        Open ->
            "Open"

        Close ->
            "Close"


name : Verb -> String
name verb =
    case verb of
        Look ->
            "Look at"

        Walk ->
            "Walk to"

        Use ->
            "Use"

        UseWith _ ->
            "Use"

        Talk ->
            "Talk to"

        PickUp ->
            "Pick up"

        Open ->
            "Open"

        Close ->
            "Close"


{-| The field a Zak-defined actor's own table names this verb's handler
by — `verb_`-prefixed, no separating underscore inside a compound verb
name, matching `design/Bank.zak`'s own real content verbatim
(`verb_lookat`, `verb_pickup`); the rest follow the same pattern but
aren't independently confirmed by any existing content (`Walk`/`UseWith`/
`Talk`/`Open`/`Close` never appear as verb fields there yet). Used by
`Actor.runScript`'s Zak-dispatch branch to find which field of a
`define_actor`-returned table to call, before ever falling back to
`Actor.elmDispatch`'s generic replies.
-}
zakField : Verb -> String
zakField verb =
    case verb of
        Walk ->
            "verb_walkto"

        Look ->
            "verb_lookat"

        Use ->
            "verb_use"

        UseWith _ ->
            "verb_usewith"

        Talk ->
            "verb_talkto"

        PickUp ->
            "verb_pickup"

        Open ->
            "verb_open"

        Close ->
            "verb_close"


codec : Codec Verb
codec =
    Codec.enum Codec.string
        [ ( "Walk", Walk )
        , ( "Look", Look )
        , ( "Use", Use )
        , ( "Talk", Talk )
        , ( "PickUp", PickUp )
        , ( "Open", Open )
        , ( "Close", Close )
        ]
