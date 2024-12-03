module Artwork.Items exposing (..)

import Artwork.ItemsFrames as Frames
import Direction exposing (Direction(..))
import List.Zipper as Zipper exposing (Zipper)
import Sprite exposing (Sprite(..))


iconSpriteIndex =
    100


url =
    "./art/items.png"


bearSprites =
    Zipper.fromCons ( 0, Still Frames.itemsBear East ) [ ( iconSpriteIndex, Still Frames.itemsBearIcon East ) ]


bearIcon =
    Frames.itemsBearIcon


noteSprites =
    Zipper.fromCons ( 0, Still Frames.itemsNote East ) [ ( iconSpriteIndex, Still Frames.itemsNoteIcon East ) ]


noteIcon =
    Frames.itemsNoteIcon


clockSprite =
    Zipper.singleton ( 0, Still Frames.itemsClock East )


doorSprites =
    Zipper.fromCons ( 0, Still Frames.itemsDoorClosed East ) [ ( 1, Still Frames.itemsDoorOpen East ) ]
