module Artwork.Items exposing (..)

import Artwork.ItemsFrames as Frames
import List.Zipper as Zipper exposing (Zipper)
import Sprite exposing (Sprite(..))

atlas = 
    "items"

lighterSprites =
    Zipper.singleton ( 0, Still Frames.itemsLighterFrame )


torchSprites =
    Zipper.singleton ( 0, Still Frames.itemsTorchFrame )
