module Scripts.TestRoom exposing (..)

import Game exposing (Script(..))
import Scripts.Api exposing (..)

bearScript : Script
bearScript =
    makeScript
        |> onUse (\_ _ -> [ heroSay "I'd better not to touch it." ])
