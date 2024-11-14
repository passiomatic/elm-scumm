module Scripts.TestRoom exposing (..)

-- import Game exposing (ActorId, RoomId)

import Actor exposing (ActorScript)
import Scripts.Shared exposing (..)


bearScript : ActorScript
bearScript =
    Actor.defaultScripts
        |> Actor.setUseScript (\_ _ -> [ say "I'd better not to touch it." ])
