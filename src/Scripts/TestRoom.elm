module Scripts.TestRoom exposing (..)

import Artwork.Items as Items
import Game exposing (Script(..))
import Scripts.Api exposing (..)
import Room

bearScript : Script
bearScript =
    -- @@TODO Remove me
    makeScript
        |> onUse (\_ _ -> [ heroSay "I'd better not to touch it." ])

bearDef =
    { id = "Bear"
    , atlasUrl = Items.url
    , sprites = Items.bearSprites
    , script =
        makeScript
            |> onUse (\_ _ -> [ heroSay "I'd better not to touch it." ])
    }


room =
    Room.make "TestRoom"
        |> Room.setArtworkUrl "./art/TestRoom.png"