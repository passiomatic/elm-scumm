module Artwork.HeroFrames exposing (..)

{-| Animation frames for 'Hero' actor(s).
-}

import Sprite exposing (Frame)


atlasUrl =
  "./art/hero.png"

heroIdleEastFrame: Frame
heroIdleEastFrame = 
  { x = 0, width = 32, y = 0, height = 78 }


heroIdleNorthFrame: Frame
heroIdleNorthFrame = 
  { x = 32, width = 32, y = 0, height = 78 }


heroIdleSouthFrame: Frame
heroIdleSouthFrame = 
  { x = 64, width = 32, y = 0, height = 78 }


heroWalkEastFrames: ( Frame, List Frame )
heroWalkEastFrames = 
  ({ x = 96, width = 33, y = 0, height = 78 }
   , [{ x = 129, width = 33, y = 0, height = 78 }
    , { x = 162, width = 35, y = 0, height = 78 }
    , { x = 197, width = 33, y = 0, height = 78 }
    , { x = 230, width = 34, y = 0, height = 78 }
    , { x = 264, width = 33, y = 0, height = 78 }
    , { x = 297, width = 37, y = 0, height = 78 }
    , { x = 334, width = 33, y = 0, height = 78 }
    ] )


heroWalkNorthFrames: ( Frame, List Frame )
heroWalkNorthFrames = 
  ({ x = 367, width = 33, y = 0, height = 78 }
   , [{ x = 400, width = 33, y = 0, height = 78 }
    , { x = 433, width = 33, y = 0, height = 78 }
    , { x = 466, width = 33, y = 0, height = 78 }
    , { x = 499, width = 33, y = 0, height = 78 }
    , { x = 532, width = 33, y = 0, height = 78 }
    , { x = 565, width = 33, y = 0, height = 78 }
    , { x = 598, width = 33, y = 0, height = 78 }
    ] )


heroWalkSouthFrames: ( Frame, List Frame )
heroWalkSouthFrames = 
  ({ x = 631, width = 33, y = 0, height = 78 }
   , [{ x = 664, width = 33, y = 0, height = 78 }
    , { x = 697, width = 33, y = 0, height = 78 }
    , { x = 730, width = 33, y = 0, height = 78 }
    , { x = 763, width = 33, y = 0, height = 78 }
    , { x = 796, width = 33, y = 0, height = 78 }
    , { x = 829, width = 33, y = 0, height = 78 }
    , { x = 862, width = 33, y = 0, height = 78 }
    ] )


