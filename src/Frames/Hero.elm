module Frames.Hero exposing (..)

{-| Animation frames for 'Hero' actor.
-}

import Sprite exposing (Frame)


atlasUrl =
  "hero.png"

heroIdleEastFrames: ( Frame, List Frame )
heroIdleEastFrames = 
  ({ x = 0, width = 31, y = 0, height = 77 }
   , [    ] )

heroIdleNorthFrames: ( Frame, List Frame )
heroIdleNorthFrames = 
  ({ x = 32, width = 31, y = 0, height = 77 }
   , [    ] )

heroIdleSouthFrames: ( Frame, List Frame )
heroIdleSouthFrames = 
  ({ x = 64, width = 31, y = 0, height = 77 }
   , [    ] )

heroWalkEastFrames: ( Frame, List Frame )
heroWalkEastFrames = 
  ({ x = 96, width = 32, y = 0, height = 77 }
   , [{ x = 129, width = 32, y = 0, height = 77 }
    , { x = 162, width = 34, y = 0, height = 77 }
    , { x = 197, width = 32, y = 0, height = 77 }
    , { x = 230, width = 33, y = 0, height = 77 }
    , { x = 264, width = 32, y = 0, height = 77 }
    , { x = 297, width = 36, y = 0, height = 77 }
    , { x = 334, width = 32, y = 0, height = 77 }
    ] )

heroWalkNorthFrames: ( Frame, List Frame )
heroWalkNorthFrames = 
  ({ x = 367, width = 32, y = 0, height = 77 }
   , [{ x = 400, width = 32, y = 0, height = 77 }
    , { x = 433, width = 32, y = 0, height = 77 }
    , { x = 466, width = 32, y = 0, height = 77 }
    , { x = 499, width = 32, y = 0, height = 77 }
    , { x = 532, width = 32, y = 0, height = 77 }
    , { x = 565, width = 32, y = 0, height = 77 }
    , { x = 598, width = 32, y = 0, height = 77 }
    ] )

heroWalkSouthFrames: ( Frame, List Frame )
heroWalkSouthFrames = 
  ({ x = 631, width = 32, y = 0, height = 77 }
   , [{ x = 664, width = 32, y = 0, height = 77 }
    , { x = 697, width = 32, y = 0, height = 77 }
    , { x = 730, width = 32, y = 0, height = 77 }
    , { x = 763, width = 32, y = 0, height = 77 }
    , { x = 796, width = 32, y = 0, height = 77 }
    , { x = 829, width = 32, y = 0, height = 77 }
    , { x = 862, width = 32, y = 0, height = 77 }
    ] )

