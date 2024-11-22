module Verb exposing (codec, label, verbs)

import Codec exposing (Codec, Error, Value)
import Game exposing (Verb(..))


verbs =
    [ Close
    , Look
    , PickUp
    , Open
    , Talk
    , Use
    , Walk
    ]


label : Verb -> String
label verb =
    case verb of
        Look ->
            "Look at"

        Walk ->
            "Walk to"

        Use ->
            "Use"

        -- UseWith _ ->
        --     "Use with"
        Talk ->
            "Talk to"

        PickUp ->
            "Pick up"

        Open ->
            "Open"

        Close ->
            "Close"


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
