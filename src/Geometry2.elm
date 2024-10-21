module Geometry exposing (SegmentPosition(..), lineSegmentInsideConvexPolygon)

import Canvas exposing (Point)


type SegmentPosition
    = EntirelyInside
    | EntirelyOutside
    | Intersects Point


type alias LineSegment =
    { start : Point, end : Point }


lineSegmentInsideConvexPolygon : LineSegment -> List Point -> SegmentPosition
lineSegmentInsideConvexPolygon segment polygon =
    let
        ( x1, y1 ) =
            segment.start

        ( x2, y2 ) =
            segment.end

        crossProduct points =
            case points of
                [] ->
                    0

                [ _ ] ->
                    0

                p1 :: p2 :: rest ->
                    let
                        ( x3, y3 ) =
                            p1

                        ( x4, y4 ) =
                            p2
                    in
                    (x4 - x3)
                        * (y1 - y3)
                        - (y4 - y3)
                        * (x1 - x3)
                        + crossProduct (p2 :: rest)

        crossProducts =
            List.map (\p -> crossProduct (p :: polygon)) polygon
    in
    if List.all (\cp -> cp >= 0) crossProducts then
        EntirelyInside

    else if List.all (\cp -> cp <= 0) crossProducts then
        EntirelyOutside

    else
        let
            intersection =
                findIntersectionPoint segment polygon
        in
        case intersection of
            Just p ->
                Intersects p

            Nothing ->
                EntirelyOutside

{-
The findIntersectionPoint function takes two Line values as input and returns a Maybe Point value. It calculates the intersection point of the two lines using the formula for the intersection of two line segments.

The function first calculates the denominator of the intersection formula. If the denominator is 0, it means the lines are parallel, and the function returns Nothing.

If the denominator is not 0, the function calculates the parametric values t and u that represent the intersection point. If the values of t and u are between 0 and 1, it means the intersection point is within the line segments, and the function returns the intersection point as a Point value. Otherwise, it returns Nothing.
-}
findIntersectionPoint : LineSegment -> LineSegment -> Maybe Point
findIntersectionPoint p q =

    -- t = (q − p) × s / (r × s)
    let
        ( x1, y1 ) = p.start
        ( x2, y2 ) = p.end
        ( x3, y3 ) = q.start
        ( x4, y4 ) = q.end

        denominator =
            (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4)
    in
        if denominator == 0 then
            Nothing
        else
            let
                t =
                    ((x1 - x3) * (y3 - y4) - (y1 - y3) * (x3 - x4)) / denominator

                u =
                    -((x1 - x2) * (y1 - y3) - (y1 - y2) * (x1 - x3)) / denominator
            in
            if t >= 0 && t <= 1 && u >= 0 && u <= 1 then
                Just
                    { x =
                        x1 + t * (x2 - x1)
                    , y =
                        y1 + t * (y2 - y1)
                    }
            else
                Nothing

-- findIntersectionPoint : Segment -> Polygon -> Maybe Point
-- findIntersectionPoint segment polygon =
--     let
--         line =
--             segmentToLine segment
--     in
--     polygon
--         |> List.map (segmentToLine << segmentFromPoints)
--         |> List.filterMap (findIntersection line)
--         |> List.head

