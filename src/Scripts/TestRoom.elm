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
        |> Actor.setWalkScript 
            (\door _ ->
                if door |> hasTag "open" then
                    [ exitRoomViaDoor door ]
                else
                    []
            )
        |> Actor.setOpenScript
            (\door _ ->
                if hasTag "open" door then
                    [ say "It is already open."
                    ]

                else
                    [ addTag door.id "open"
                    , wait 0.6
                    , setSpriteIndex door.id doorOpen
                    ]
            )
        |> Actor.setCloseScript
            (\door _ ->
                if not (hasTag "open" door) then
                    [ say "It is already closed."
                    ]

                else
                    [ removeTag door.id "open"
                    , wait 0.6
                    , setSpriteIndex door.id doorClosed
                    ]
            )
