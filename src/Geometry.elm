module Geometry exposing (Rect, isPointInside, toCanvasPoint, toRoomPoint, toVec2, rectCodec)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Canvas exposing (Point)
import Codec exposing (Codec, Error, Value)


type alias Rect =
    { position : Vec2, width : Float, height : Float }


toCanvasPoint : Point -> { a | height : Float } -> Point
toCanvasPoint ( x, y ) { height } =
    ( x, height - y )


toRoomPoint : Point -> { a | height : Float } -> Point
toRoomPoint ( x, y ) { height } =
    ( x, height - y )


isPointInside : Point -> Rect -> Bool
isPointInside ( x, y ) { position, width, height } =
    let
        ( x2, y2 ) =
            ( position.x, position.y )
    in
    x < x2 + width && x > x2 && y < y2 + height && y > y2


toVec2 : Point -> Vec2
toVec2 ( x, y ) =
    vec2 x y



-- toPoint: Vec2 -> Point
-- toPoint v =
--     (v.x, v.y)


rectCodec : Codec Rect
rectCodec =
    Codec.object Rect
        |> Codec.field "position" .position Vector2.codec
        |> Codec.field "width" .width Codec.float
        |> Codec.field "height" .height Codec.float
        |> Codec.buildObject
