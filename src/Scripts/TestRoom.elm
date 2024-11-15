module Scripts.TestRoom exposing (..)

import Game exposing (Script(..))
import Scripts.Api exposing (..)
import Actor

bearScript : Script
bearScript =
    makeScript
        |> Actor.setUseScript (\_ _ -> [ heroSay "I'd better not to touch it." ])
