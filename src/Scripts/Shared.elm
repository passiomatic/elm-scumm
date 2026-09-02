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


{-| **Broken by the removal of `Actor.tags`/`links`/`stats`** — this used to
track a door's open/closed state via an "open" tag, and its room-to-room
destination via an "exitTo" link, neither of which has a replacement yet
(per the "everything game-specific lives in Zak records" direction). Every
handler below reports that gap via `ScriptError` instead of silently
guessing at new behavior.
-}
doorScript : Script
doorScript =
    itemScript
        |> onWalk
            (\door _ ->
                [ error ("Door " ++ door.id ++ ": open/closed state and room-to-room link have no home since Actor.tags/links were removed.") ]
            )
        |> onOpen
            (\door _ ->
                [ error ("Door " ++ door.id ++ ": open/closed state has no home since Actor.tags was removed.") ]
            )
        |> onClose
            (\door _ ->
                [ error ("Door " ++ door.id ++ ": open/closed state has no home since Actor.tags was removed.") ]
            )
