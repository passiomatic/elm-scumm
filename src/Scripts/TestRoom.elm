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
    , atlas = Items.atlas
    , sprites = Items.bearSprites
    , icon = Just Items.bearIcon
    , script =
        itemScript
            |> onUse (\_ _ -> [ heroSay "I'd better not to touch it." ])
    , zakBehavior = Nothing
    }


noteDef =
    { id = "Note"
    , atlas = Items.atlas
    , sprites = Items.noteSprites
    , icon = Just Items.noteIcon
    , script = itemScript
    , zakBehavior = Nothing
    }


doorDef =
    { id = "Door"
    , atlas = Items.atlas
    , sprites = Items.doorSprites
    , icon = Nothing
    , script = doorScript
    , zakBehavior = Nothing
    }


wallClockDef =
    { id = "WallClock"
    , atlas = Items.atlas
    , sprites = Items.clockSprite
    , icon = Nothing
    , script = itemScript
    , zakBehavior = Nothing
    }


door2Def =
    { id = "Door2"
    , atlas = Items.atlas
    , sprites = Items.doorSprites
    , icon = Nothing
    , script = doorScript
    , zakBehavior = Nothing
    }


door3Def =
    { id = "Door3"
    , atlas = Items.atlas
    , sprites = Items.doorSprites
    , icon = Nothing
    , script = doorScript
    , zakBehavior = Nothing
    }


sheriffDef =
    { id = "Sheriff"
    , atlas = Hero.atlas
    , sprites = Hero.heroSprites
    , icon = Nothing
    , script =
        npcScript
            |> onTalk (\_ _ -> [ heroSay "Busy day, uh?", say "Get lost. We don't like strangers here." "Sheriff" ])
    , zakBehavior = Nothing
    }


room =
    Room.make "TestRoom"
        |> Room.setArtworkUrl "./art/TestRoom.png"
        |> Room.setWalkGraph WalkAreas.walkTestRoom



-- !CODEGEN walk