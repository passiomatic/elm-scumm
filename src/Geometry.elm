module Geometry exposing (Rect, isPointInside, toCanvasPoint, toRoomPoint)

import Canvas exposing (Point)


type alias Rect =
    { position : Point, width : Float, height : Float }


toCanvasPoint : Point -> { a | width : Float, height : Float } -> Point
toCanvasPoint ( x, y ) { width, height } =
    ( x, height - y )


toRoomPoint : Point -> { a | width : Float, height : Float } -> Point
toRoomPoint ( x, y ) { width, height } =
    ( x, height - y )


--isPointInside : Point -> { a | position : Point, width : Float, height : Float } -> Bool
isPointInside : Point -> Rect -> Bool
isPointInside ( x, y ) { position, width, height } =
    let
        (x2, y2) =
            position
    in
    x < x2 + width && x > x2 && y < y2 + height && y > y2



-- vectorAdd: Point -> Point -> Point 