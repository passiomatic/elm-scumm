module Verb exposing (codec, label, line, verbs)

import Codec exposing (Codec, Error, Value)
import Dict exposing (Dict)
import Game exposing (Actor, ActorId, Verb(..))
import Actor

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
            case Actor.get otherId actors of 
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


label : Verb -> String
label verb =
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
