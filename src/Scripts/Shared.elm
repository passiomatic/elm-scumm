module Scripts.Shared exposing (doorScript, makeScript)

import Actor
import AltMath.Vector2 as Vector2 exposing (Vec2)
import Game exposing (Actor, ActorId, RoomId, Script(..))
import Scripts.Api exposing (..)



-- DOORS


doorOpenIndex =
    1


doorClosedIndex =
    0


makeScript : Script
makeScript =
    Script
        { walkTo = \_ _ -> []
        , lookAt = \target _ -> [ heroSay target.description ]
        , use = \_ _ -> [ heroSay "It doesn't seem to work." ]
        , useWith = \_ _ _ -> [ heroSay "Nice try." ]
        , talkTo = \_ _ -> []
        , pickUp =
            \target _ ->
                if hasTag "item" target then
                    [ heroSay "Uhm, this might be useful later."

                    -- , wait 0.6
                    , pickUp target
                    ]

                else
                    [ heroSay "I cannot pick that up."
                    ]
        , open = \_ _ -> [ heroSay "It doesn't seem to open." ]
        , close = \_ _ -> [ heroSay "I cannot close that." ]
        }


doorScript : Script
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
