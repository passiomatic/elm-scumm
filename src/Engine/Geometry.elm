module Engine.Geometry exposing
    ( Rect
    , isPointInside
    , lerp
    , rectCodec
    , rectZero
    , toVec2
    )

import AltMath.Vector2 exposing (Vec2, vec2)
import Codec exposing (Codec)


type alias Rect =
    { x : Float, y : Float, width : Float, height : Float }


rectZero =
    Rect 0 0 0 0


isPointInside : Vec2 -> Rect -> Bool
isPointInside { x, y } rect =
    x < rect.x + rect.width && x > rect.x && y < rect.y + rect.height && y > rect.y


{-| Linearly interpolate from one value to another.
-}
lerp : Float -> Float -> Float -> Float
lerp start end fraction =
    (end - start) * fraction + start


toVec2 : ( Float, Float ) -> Vec2
toVec2 ( x, y ) =
    vec2 x y


rectCodec : Codec Rect
rectCodec =
    Codec.object Rect
        |> Codec.field "x" .x Codec.float
        |> Codec.field "y" .y Codec.float
        |> Codec.field "width" .width Codec.float
        |> Codec.field "height" .height Codec.float
        |> Codec.buildObject
