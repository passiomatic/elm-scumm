module Scripts.TestRoom exposing (..)

import Artwork.Items as Items
import Game exposing (Script(..))
import Room
import Scripts.Api exposing (..)
import Scripts.Shared exposing (..)


bearDef =
    { id = "Bear"
    , atlasUrl = Items.url
    , sprites = Items.bearSprites
    , script =
        itemScript
            |> onUse (\_ _ -> [ heroSay "I'd better not to touch it." ])
    }


noteDef =
    { id = "Note"
    , atlasUrl = Items.url
    , sprites = Items.noteSprites
    , script = itemScript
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
    , script = itemScript
    }


door2Def =
    { id = "Door2"
    , atlasUrl = Items.url
    , sprites = Items.doorSprites
    , script = doorScript
    }

door3Def =
    { id = "Door3"
    , atlasUrl = Items.url
    , sprites = Items.doorSprites
    , script = doorScript
    }

room =
    Room.make "TestRoom"
        |> Room.setArtworkUrl "./art/TestRoom.png"