module Artwork.Items exposing (..)

import Artwork.ItemsFrames as Frames
import Direction exposing (Direction(..))
import List.Zipper as Zipper exposing (Zipper)
import Sprite exposing (Sprite(..))


atlas =
    "items"


bearSprites =
    Zipper.singleton ( 0, Still Frames.itemsBearFrame East )


noteSprites =
    Zipper.singleton ( 0, Still Frames.itemsNoteFrame East )


clockSprite =
    Zipper.singleton ( 0, Still Frames.itemsClockFrame East )
