module Scripts.TestRoom exposing (..)

import Actor
import Artwork.Hero as Hero
import Artwork.Items as Items
import Engine exposing (Script(..))
import Room
import Scripts.Api exposing (..)
import Scripts.Shared exposing (..)
import WalkAreas


bear =
    Actor.template "Bear"
        Items.atlas
        Items.bearSprites
        (Just Items.bearIcon)
        (itemScript |> onUse (\_ _ -> [ heroSay "I'd better not to touch it." ]))


note =
    Actor.template "Note" Items.atlas Items.noteSprites (Just Items.noteIcon) itemScript


door =
    Actor.template "Door" Items.atlas Items.doorSprites Nothing doorScript


wallClock =
    Actor.template "WallClock" Items.atlas Items.clockSprite Nothing itemScript


door2 =
    Actor.template "Door2" Items.atlas Items.doorSprites Nothing doorScript


door3 =
    Actor.template "Door3" Items.atlas Items.doorSprites Nothing doorScript


{-| No `onTalk` override -- Sheriff's talk-to behavior now comes from
`src/Game/Boot.zak` (`Engine.Boot.attachBehaviors`), which
`Actor.zakDispatch` tries before ever falling back to `npcScript`'s own
base `talkTo`. Left as `npcScript` unchanged, not removed entirely: if
attaching Zak behavior ever fails for Sheriff specifically, this is the
visible fallback ("I'd better not to bother him"), not a silent no-op.
-}
sheriff =
    Actor.template "Sheriff" Hero.atlas Hero.heroSprites Nothing npcScript


room =
    Room.make "TestRoom"
        |> Room.setArtworkUrl "./art/TestRoom.png"
        |> Room.setWalkGraph WalkAreas.walkTestRoom



-- !CODEGEN walk