module Artwork.Hero exposing (..)

import Artwork.HeroFrames as Frames
import Direction exposing (Direction(..))
import List.Zipper as Zipper exposing (Zipper)
import Sprite exposing (Sprite(..), walkIndex)


atlas =
    "hero"


heroSprites : Zipper ( Int, Sprite )
heroSprites =
    -- Reuse east frames for west
    Zipper.fromCons ( 1, Still Frames.heroIdleNorthFrame North )
        [ ( 2, Still Frames.heroIdleEastFrame East )
        , ( 3, Still Frames.heroIdleSouthFrame South )
        , ( 4, Still Frames.heroIdleEastFrame West )
        , ( walkIndex + 1, heroWalkNorth )
        , ( walkIndex + 2, heroWalkEast )
        , ( walkIndex + 3, heroWalkSouth )
        , ( walkIndex + 4, heroWalkEast )
        ]



-- IDLE


-- heroIdleNorth : Sprite
-- heroIdleNorth =
--     Still Frames.heroIdleNorthFrame North


-- heroIdleEast : Sprite
-- heroIdleEast =
--     Still Frames.heroIdleEastFrame East


-- heroIdleSouth : Sprite
-- heroIdleSouth =
--     Still Frames.heroIdleSouthFrame East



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
