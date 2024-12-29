module Artwork.Hero exposing (..)

import Artwork.HeroFrames as Frames
import Direction exposing (Direction(..))
import List.Zipper as Zipper exposing (Zipper)
import Sprite exposing (Sprite(..), Side(..), Atlas(..))

atlas =
    FromUrl "./art/hero.png"


heroSprites : Zipper ( Int, Sprite )
heroSprites =
    -- Reuse right frames for left
    Zipper.fromCons ( 1, Still Frames.heroIdleNorth Any )
        [ ( 2, Still Frames.heroIdleEast Right )
        , ( 3, Still Frames.heroIdleSouth Any )
        , ( 4, Still Frames.heroIdleEast Right )
        , ( Sprite.walkIndex + 1, heroWalkNorth )
        , ( Sprite.walkIndex + 2, heroWalkEast )
        , ( Sprite.walkIndex + 3, heroWalkSouth )
        , ( Sprite.walkIndex + 4, heroWalkEast )
        ]



-- WALK


heroWalkNorth : Sprite
heroWalkNorth =
    Animated
        { frameDuration = 142
        , frameCount = 8
        , side = Any
        , frames = Frames.heroWalkNorthFrames
        }


heroWalkEast : Sprite
heroWalkEast =
    Animated
        { frameDuration = 142
        , frameCount = 8
        , side = Right
        , frames = Frames.heroWalkEastFrames
        }


heroWalkSouth : Sprite
heroWalkSouth =
    Animated
        { frameDuration = 142
        , frameCount = 8
        , side = Any
        , frames = Frames.heroWalkSouthFrames
        }
