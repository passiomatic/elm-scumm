module Artwork.Hero exposing (..)

import Artwork.HeroFrames as Frames
import Direction exposing (Direction(..))
import List.Zipper as Zipper exposing (Zipper)
import Sprite exposing (Sprite(..))


atlas =
    "hero"



-- IDLE


heroIdleNorth : Sprite
heroIdleNorth =
    Still Frames.heroIdleNorthFrame


heroIdleEast : Sprite
heroIdleEast =
    Still Frames.heroIdleEastFrame


heroIdleSouth : Sprite
heroIdleSouth =
    Still Frames.heroIdleSouthFrame


heroIdleWest : Sprite
heroIdleWest =
    Still Frames.heroIdleEastFrame



-- WALK


heroWalkNorth : Sprite
heroWalkNorth =
    Animated
        { frameDuration = 142
        , frameCount = 8
        , side = North
        , frames = Frames.heroWalkNorthFrames
        }


heroWalkEast : Sprite
heroWalkEast =
    Animated
        { frameDuration = 142
        , frameCount = 8
        , side = East
        , frames = Frames.heroWalkEastFrames
        }


heroWalkSouth : Sprite
heroWalkSouth =
    Animated
        { frameDuration = 142
        , frameCount = 8
        , side = South
        , frames = Frames.heroWalkSouthFrames
        }


heroSprites : Zipper ( Int, Sprite )
heroSprites =
    -- Reuse east frames for west
    Zipper.fromCons ( 0, heroIdleEast ) [ ( 1, heroWalkNorth ), ( 2, heroWalkEast ), ( 3, heroWalkSouth ), ( 4, heroIdleEast ) ]
