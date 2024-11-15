module Scripts.TestRoom exposing (..)

-- import Game exposing (ActorId, RoomId)

import Game exposing (ActorScript(..))
import Scripts.Api exposing (..)
-- import Scripts.Shared as Shared
import Actor

bearScript : ActorScript
bearScript =
    Actor.defaultScripts
        |> Actor.setUseScript (\_ _ -> [ heroSay "I'd better not to touch it." ])
