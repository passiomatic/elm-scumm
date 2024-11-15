module Scripts.Shared exposing (doorScript)

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2)
import Game exposing (Actor, ActorId, RoomId, Script(..))
import Scripts.Api exposing (..)



-- DOORS


doorOpenIndex =
    1


doorClosedIndex =
    0


doorScript : Script
doorScript =
    makeScript
        |> onWalk
            (\door _ ->
                if hasTag "open" door then
                    [ heroExitRoomViaDoor door ]

                else
                    []
            )
        |> onOpen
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
        |> onClose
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
