module Geometry2 exposing (..)

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2


{-| Write an Elm function that checks if a given segment in a 2D space intersects (or not) a given convex polygon. In doing that assume the following:

  - You have a Vec2 type which is a record of { x: Float, y: Float }
  - The Vec2 type has standard linear algebra operations like Vector2.dot, Vector2.cross, Vector2.add, Vector2.sub, etc.
  - The polygon can be expressed like a list of Vec2 (points), that is: List Vec2
  - The segment can be thought as a pair or Vec2 points, with a start and end positions
  - The function should return a custom type to cover every case (segment entirely inside, entirely outside or intersecting), and if the segment intersects the convex polygon it must return the point where the intersection is

-}
type Intersection
    = EntirelyInside
    | EntirelyOutside
    | Intersecting (List Vec2)



-- 
{-| Function to check if two line segments intersect, 
  see https://stackoverflow.com/a/565282
-}
segmentIntersectsSegment : Vec2 -> Vec2 -> Vec2 -> Vec2 -> Maybe Vec2
segmentIntersectsSegment p1 p2 q1 q2 =
    let
        crossProduct v1 v2 =
            (v1.x * v2.y) - (v1.y * v2.x)

        -- subtract v1 v2 =
        --     { x = v1.x - v2.x, y = v1.y - v2.y }

        d =
            Vector2.sub q2 q1

        e =
            Vector2.sub p2 p1

        den =
            crossProduct d e

        t =
            crossProduct (Vector2.sub q1 p1) d / den

        u =
            crossProduct (Vector2.sub q1 p1) e / den

        intersectionPoint =
            { x = p1.x + t * e.x, y = p1.y + t * e.y }
    in
    if den /= 0 && t >= 0 && t <= 1 && u >= 0 && u <= 1 then
        Just intersectionPoint

    else
        Nothing



-- Function to check if a segment intersects with a convex polygon


checkSegmentIntersection : ( Vec2, Vec2 ) -> List Vec2 -> Intersection
checkSegmentIntersection ( p1, p2 ) polygon =
    let
        -- Helper function to check if a point is inside the polygon
        pointInPolygon : Vec2 -> List Vec2 -> Bool
        pointInPolygon point poly =
            let
                edgeCrossProducts =
                    List.map2 (\v1 v2 -> (point.x - v1.x) * (v2.y - v1.y) - (point.y - v1.y) * (v2.x - v1.x)) poly (List.append (List.drop 1 poly) [ List.head poly ])
            in
            List.all (\cp -> cp >= 0) edgeCrossProducts || List.all (\cp -> cp <= 0) edgeCrossProducts

        -- Check if both endpoints of the segment are inside the polygon
        bothPointsInside =
            pointInPolygon p1 polygon && pointInPolygon p2 polygon

        -- Helper function to find intersections with polygon edges
        findIntersections : List Vec2 -> List (Maybe Vec2)
        findIntersections poly =
            List.map (\( v1, v2 ) -> segmentIntersectsSegment p1 p2 v1 v2) (List.zip poly (List.drop 1 poly ++ [ List.head poly ]))

        intersections =
            List.filterMap identity (findIntersections polygon)
    in
    if bothPointsInside then
        EntirelyInside

    else if List.isEmpty intersections then
        EntirelyOutside

    else
        Intersecting intersections
