module Artwork.ItemsFrames exposing (..)

{-| Animation frames for 'Items' actor(s).
-}

import Sprite exposing (Frame)


atlasUrl =
  "./art/items.png"

itemsBearFrame: Frame
itemsBearFrame = 
  { x = 0, width = 27, y = 0, height = 20 }


itemsClockFrame: Frame
itemsClockFrame = 
  { x = 0, width = 17, y = 20, height = 18 }


itemsNoteFrame: Frame
itemsNoteFrame = 
  { x = 0, width = 32, y = 38, height = 20 }


