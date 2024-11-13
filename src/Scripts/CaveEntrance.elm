module Scripts.CaveEntrance exposing (..)

-- import Game exposing (ActorId, RoomId)

import Actor exposing (ActorScript)
import Scripts.Shared exposing (..)


bearScript : ActorScript
bearScript =
    Actor.defaultScripts
        |> Actor.setUseScript (\_ _ -> [ say "I'd better not to touch it." ])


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
                    , setSpriteIndex target.id 1
                    ]
            )
        |> Actor.setCloseScript
            (\target _ ->
                if not (Actor.hasTag "open" target) then
                    [ say "It is already closed."
                    ]

                else
                    [ removeTag target.id "open"                    
                    , setSpriteIndex target.id 0
                    ]
            )
