module Artwork.Items exposing (..)

import Artwork.ItemsFrames as Frames
import Direction exposing (Direction(..))
import List.Zipper as Zipper exposing (Zipper)
import Sprite exposing (Sprite(..))


url =
    "./art/items.png"


bearSprites =
    Zipper.singleton ( 0, Still Frames.itemsBearFrame East )


noteSprites =
    Zipper.singleton ( 0, Still Frames.itemsNoteFrame East )


clockSprite =
    Zipper.singleton ( 0, Still Frames.itemsClockFrame East )


doorSprites =
    Zipper.fromCons ( 0, Still Frames.itemsDoorClosedFrame East ) [ ( 1, Still Frames.itemsDoorOpenFrame East ) ]
