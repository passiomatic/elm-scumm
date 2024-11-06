module Artwork.ItemsFrames exposing (..)

{-| Animation frames for 'Items' actor.
-}

import Sprite exposing (Frame)


atlasUrl =
  "./art/items.png"

itemsLighterFrame: Frame
itemsLighterFrame = 
  { x = 0, width = 19, y = 0, height = 19 }


itemsTorchFrame: Frame
itemsTorchFrame = 
  { x = 20, width = 19, y = 0, height = 19 }


