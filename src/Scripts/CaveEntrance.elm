module Scripts.CaveEntrance exposing (..)

-- import Game exposing (ActorId, RoomId)

import Actor exposing (ActorScript)
import Scripts.Shared exposing (..)


bearScript : ActorScript
bearScript =
    Actor.defaultScripts
        |> Actor.setUseScript (\_ _ -> [ say "This shit ain't gonna work." ])


doorScript : ActorScript
doorScript =
    Actor.defaultScripts
        |> Actor.setOpenScript
            (\target _ ->
                if Actor.hasTag "open" target then
                    [ walkTo target.usePosition
                    , say "It is already open."
                    ]

                else
                    [ walkTo target.usePosition
                    , addTag target.id "open"
                    , setSpriteIndex target.id 1
                    ]
            )
        |> Actor.setCloseScript
            (\target _ ->
                if not (Actor.hasTag "open" target) then
                    [ walkTo target.usePosition
                    , say "It is already closed."
                    ]

                else
                    [ walkTo target.usePosition 
                    , removeTag target.id "open"                    
                    , setSpriteIndex target.id 0
                    ]
            )
