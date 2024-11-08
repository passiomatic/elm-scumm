module Scripts.CaveEntrance exposing (..)

import Actor exposing (ActorScript)
-- import Game exposing (ActorId, RoomId)
import Scripts.Shared exposing (..)


bearScript : ActorScript
bearScript =
    Actor.defaultScripts
        |> Actor.setUseScript (\_ _ -> [ say "This shit ain't gonna work." ])
