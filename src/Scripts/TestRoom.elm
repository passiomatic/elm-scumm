module Scripts.TestRoom exposing (..)

import Artwork.Items as Items
import Game exposing (Script(..))
import Room
import Scripts.Api exposing (..)
import Scripts.Shared exposing (..)


-- bearScript : Script
-- bearScript =
--     -- @@TODO Remove me
--     makeScript
--         |> onUse (\_ _ -> [ heroSay "I'd better not to touch it." ])


bearDef =
    { id = "Bear"
    , atlasUrl = Items.url
    , sprites = Items.bearSprites
    , script =
        makeScript
            |> onUse (\_ _ -> [ heroSay "I'd better not to touch it." ])
    }


noteDef =
    { id = "Note"
    , atlasUrl = Items.url
    , sprites = Items.noteSprites
    , script = makeScript
    }


doorDef =
    { id = "Door"
    , atlasUrl = Items.url
    , sprites = Items.doorSprites
    , script = doorScript
    }


wallClockDef =
    { id = "WallClock"
    , atlasUrl = Items.url
    , sprites = Items.clockSprite
    , script = makeScript
    }


door2Def =
    { id = "Door2"
    , atlasUrl = Items.url
    , sprites = Items.doorSprites
    , script = doorScript
    }


room =
    Room.make "TestRoom"
        |> Room.setArtworkUrl "./art/TestRoom.png"
