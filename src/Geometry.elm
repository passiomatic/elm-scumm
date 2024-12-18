module Geometry exposing
    ( Rect
    , isPointInside
    , lerp
    , rectCodec
    , rectZero
    , toVec2
    )

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Canvas exposing (Point)
import Codec exposing (Codec)


type alias Rect =
    { position : Vec2, width : Float, height : Float }


rectZero =
    Rect Vector2.zero 0 0


isPointInside : Vec2 -> Rect -> Bool
isPointInside { x, y } { position, width, height } =
    let
        ( x2, y2 ) =
            ( position.x, position.y )
    in
    x < x2 + width && x > x2 && y < y2 + height && y > y2


{-| Linearly interpolate from one value to another.
-}
lerp : Float -> Float -> Float -> Float
lerp start end fraction =
    (end - start) * fraction + start


toVec2 : Point -> Vec2
toVec2 ( x, y ) =
    vec2 x y


rectCodec : Codec Rect
rectCodec =
    Codec.object Rect
        |> Codec.field "position" .position Vector2.codec
        |> Codec.field "width" .width Codec.float
        |> Codec.field "height" .height Codec.float
        |> Codec.buildObject
