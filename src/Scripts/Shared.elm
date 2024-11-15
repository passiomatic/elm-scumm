module Scripts.Shared exposing (doorScript)

import Actor exposing (Actor, ActorScript, WorldChange(..))
import AltMath.Vector2 as Vector2 exposing (Vec2)
import Game exposing (ActorId, RoomId)
import Scripts.Api exposing (..)


-- DOORS


doorOpenIndex =
    1


doorClosedIndex =
    0


doorScript : ActorScript
doorScript =
    Actor.defaultScripts
        |> Actor.setWalkScript
            (\door _ ->
                if hasTag "open" door then
                    [ heroExitRoomViaDoor door ]

                else
                    []
            )
        |> Actor.setOpenScript
            (\door _ ->
                if hasTag "open" door then
                    [ heroSay "It is already open."
                    ]

                else
                    [ addTag "open" door
                    , wait 0.6
                    , setSpriteIndex doorOpenIndex door
                    ]
            )
        |> Actor.setCloseScript
            (\door _ ->
                if not (hasTag "open" door) then
                    [ heroSay "It is already closed."
                    ]

                else
                    [ removeTag "open" door
                    , wait 0.6
                    , setSpriteIndex doorClosedIndex door
                    ]
            )
