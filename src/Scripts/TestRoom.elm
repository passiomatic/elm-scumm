module Scripts.TestRoom exposing (..)

import Artwork.Hero as Hero
import Artwork.Items as Items
import Engine exposing (Script(..))
import Room
import Scripts.Api exposing (..)
import Scripts.Shared exposing (..)
import WalkAreas


bearDef =
    { id = "Bear"
    , atlasUrl = Items.url
    , sprites = Items.bearSprites
    , icon = Just Items.bearIcon
    , script =
        itemScript
            |> onUse (\_ _ -> [ heroSay "I'd better not to touch it." ])
    }


noteDef =
    { id = "Note"
    , atlasUrl = Items.url
    , sprites = Items.noteSprites
    , icon = Just Items.noteIcon
    , script = itemScript
    }


doorDef =
    { id = "Door"
    , atlasUrl = Items.url
    , sprites = Items.doorSprites
    , icon = Nothing
    , script = doorScript
    }


wallClockDef =
    { id = "WallClock"
    , atlasUrl = Items.url
    , sprites = Items.clockSprite
    , icon = Nothing
    , script = itemScript
    }


door2Def =
    { id = "Door2"
    , atlasUrl = Items.url
    , sprites = Items.doorSprites
    , icon = Nothing
    , script = doorScript
    }


door3Def =
    { id = "Door3"
    , atlasUrl = Items.url
    , sprites = Items.doorSprites
    , icon = Nothing
    , script = doorScript
    }


sheriffDef =
    { id = "Sheriff"
    , atlasUrl = Hero.url
    , sprites = Hero.heroSprites
    , icon = Nothing
    , script =
        npcScript
            |> onTalk (\_ _ -> [ heroSay "Busy day, uh?", say "Get lost. We don't like strangers here." "Sheriff" ])
    }


room =
    Room.make "TestRoom"
        |> Room.setArtworkUrl "./art/TestRoom.png"
        |> Room.setWalkZone WalkAreas.walkTestRoom



-- !CODEGEN: walk
