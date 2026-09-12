module Sprite exposing
    ( Animation
    , Frame
    , Side(..)
    , Sprite(..)
    , default
    , indexFromVector
    , walkIndex
    )

{-| Game sprites -- pure data (direction-indexed frame/animation selection),
no rendering. Canvas-based rendering (`render`/`renderHelp`/`frameAt`,
`Atlas`/`defaultAtlas`/`defaultTexture`) was dropped alongside the rest of
this codebase's `Canvas` removal: actor rendering goes through the WebGL
entity pipeline now (`Engine.Scene.frameEntity`, driving Delores's own
costume via `Main.elm`'s `deloresEntity`) -- what's left here is only the
`sprites : Zipper (Int, Sprite)` selection logic still genuinely read by
non-rendering actor state (`Engine.Actor.walkTo`/`placeIntoRoom`, the
`ActorSetSprite` `WorldChange`, `SaveGame.restore`'s sprite-index
preservation).
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Engine.Direction as Direction
import List.Zipper as Zipper exposing (Zipper)


walkIndex =
    10


type Sprite
    = Animated Animation
    | Still Frame Side


{-| Side the sprite is drawn.
-}
type Side
    = Left
    | Right
    | Any


type alias Animation =
    { frames : ( Frame, List Frame )
    , frameDuration : Int
    , frameCount : Int
    , side : Side
    }


type alias Frame =
    { x : Float
    , y : Float
    , width : Float
    , height : Float
    }


default : Zipper ( Int, Sprite )
default =
    Zipper.singleton ( 0, Still { x = 0, width = 21, y = 0, height = 21 } Right )


indexFromVector : Vec2 -> Int
indexFromVector =
    Vector2.toDirection >> Direction.toInt
