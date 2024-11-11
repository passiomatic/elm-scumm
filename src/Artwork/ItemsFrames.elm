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
  { x = 27, width = 17, y = 0, height = 18 }


itemsDoorClosedFrame: Frame
itemsDoorClosedFrame = 
  { x = 0, width = 38, y = 20, height = 72 }


itemsDoorOpenFrame: Frame
itemsDoorOpenFrame = 
  { x = 0, width = 38, y = 92, height = 72 }


itemsNoteFrame: Frame
itemsNoteFrame = 
  { x = 0, width = 32, y = 164, height = 20 }


