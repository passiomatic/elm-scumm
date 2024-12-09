module Scripts.Shared exposing (doorScript)

import Engine exposing (Script(..))
import Scripts.Api exposing (..)


{-| Shared scripts across game.
-}



-- DOORS


doorOpen =
    1


doorClosed =
    0


doorScript : Script
doorScript =
    itemScript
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
                    , setSpriteIndex doorOpen door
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
                    , setSpriteIndex doorClosed door
                    ]
            )
