module Scripts.TestRoom exposing (..)

import Game exposing (Script(..))
import Scripts.Api exposing (..)
import Scripts.Shared as Shared
import Actor

bearScript : Script
bearScript =
    Shared.makeScript
        |> Actor.setUseScript (\_ _ -> [ heroSay "I'd better not to touch it." ])
