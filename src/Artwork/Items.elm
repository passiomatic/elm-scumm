module Artwork.Items exposing (..)

import Artwork.ItemsFrames as Frames
import Direction exposing (Direction(..))
import List.Zipper as Zipper exposing (Zipper)
import Sprite exposing (Sprite(..), Side(..))


iconSpriteIndex =
    100


url =
    "./art/items.png"


bearSprites =
    Zipper.fromCons ( 0, Still Frames.itemsBear Any ) [ ( iconSpriteIndex, Still Frames.itemsBearIcon Any ) ]


bearIcon =
    Frames.itemsBearIcon


noteSprites =
    Zipper.fromCons ( 0, Still Frames.itemsNote Any ) [ ( iconSpriteIndex, Still Frames.itemsNoteIcon Any ) ]


noteIcon =
    Frames.itemsNoteIcon


clockSprite =
    Zipper.singleton ( 0, Still Frames.itemsClock Any )


doorSprites =
    Zipper.fromCons ( 0, Still Frames.itemsDoorClosed Any ) [ ( 1, Still Frames.itemsDoorOpen Any ) ]
