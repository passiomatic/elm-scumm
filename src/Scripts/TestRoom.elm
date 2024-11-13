module Scripts.TestRoom exposing (..)

-- import Game exposing (ActorId, RoomId)

import Actor exposing (ActorScript)
import Scripts.Shared exposing (..)


bearScript : ActorScript
bearScript =
    Actor.defaultScripts
        |> Actor.setUseScript (\_ _ -> [ say "I'd better not to touch it." ])


doorOpen =
    1


doorClosed =
    0


doorScript : ActorScript
doorScript =
    Actor.defaultScripts
        |> Actor.setOpenScript
            (\target _ ->
                if Actor.hasTag "open" target then
                    [ say "It is already open."
                    ]

                else
                    [ addTag target.id "open"
                    , wait 0.6
                    , setSpriteIndex target.id doorOpen
                    ]
            )
        |> Actor.setCloseScript
            (\target _ ->
                if not (Actor.hasTag "open" target) then
                    [ say "It is already closed."
                    ]

                else
                    [ removeTag target.id "open"
                    , wait 0.6
                    , setSpriteIndex target.id doorClosed
                    ]
            )
