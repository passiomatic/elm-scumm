module Artwork.ItemsFrames exposing (..)

{-| Animation frames for 'Items' actor(s).
-}

import Sprite exposing (Frame)


atlasUrl =
  "./art/items.png"

itemsBearFrame: Frame
itemsBearFrame = 
  { x = 0, width = 27, y = 0, height = 20 }


itemsNoteFrame: Frame
itemsNoteFrame = 
  { x = 27, width = 32, y = 0, height = 20 }


