module Scripts.CaveEntrance exposing (..)

import Actor exposing (ActorScript)
-- import Game exposing (ActorId, RoomId)


torchScript : ActorScript
torchScript =
    Actor.defaultScripts
        |> Actor.setUseScript (\_ _ -> [ Actor.say "This shit ain't gonna work." ])
