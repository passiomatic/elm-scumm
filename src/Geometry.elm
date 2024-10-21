module Geometry exposing (toCanvasPoint, toRoomPoint, Rect)

import Canvas exposing (Point)

type alias Rect =
    { position : Point, width : Float, height : Float }


toCanvasPoint : Point -> { a | width : Float, height : Float } -> Point
toCanvasPoint ( x, y ) { width, height } =
    ( x, height - y )


toRoomPoint : Point -> { a | width : Float, height : Float } -> Point
toRoomPoint ( x, y ) { width, height } =
    ( x, height - y )


isPointInside : Point -> { a | position : Point, width : Float, height : Float } -> Bool
isPointInside (x,y)  { position, width, height  }  =
    let
        x2 =
            position.x  

        y2 =
           position.y
    in
    x < x2 + width && x > x2 && y < y2 + height && y > y2