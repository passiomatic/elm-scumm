module Pathfinding exposing (..)

{-| <https://www.david-gouveia.com/pathfinding-on-a-2d-polygonal-map>
-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Graph exposing (Graph)
import Pixels exposing (Pixels)
import Point2d exposing (Point2d)
import Polygon2d exposing (Polygon2d)
import Vector2d exposing (Vector2d)
import Quantity exposing (Quantity, Product)
import LineSegment2d exposing (LineSegment2d)

{-| A coordinate system where (0, 0) is the top left corner
of the screen, positive X is to the right, and positive Y
is down.
-}
type TopLeftCoordinates
    = TopLeftCoordinates


walkTestRoom =
    [ Point2d.pixels 5 180
    , Point2d.pixels 314 180
    , Point2d.pixels 313 118
    , Point2d.pixels 5 117
    ]


walk =
    Polygon2d.withHoles [] walkTestRoom


{-| So, here’s the process needed to create the graph:

First, create a graph node for each concave vertex of the polygon. If the polygon has holes, then you should also include the convex vertices of the hole polygons.
Run a line-of-sight algorithm between each pair of graph nodes and link those which are in direct line-of-sight from each other.

-}
makeGraph : Polygon2d Pixels TopLeftCoordinates -> Graph
makeGraph polygon =
    let
        -- Extract vertices from the polygon
        vertices =
            Polygon2d.outerLoop polygon

        -- Filter concave vertices
        concaveVertices =
            List.filter isConcave vertices

        -- Create graph nodes from concave vertices
        nodes =
            List.map Graph.node concaveVertices

        -- Function to check line-of-sight between two nodes
        hasLineOfSight node1 node2 =
            -- Placeholder for line-of-sight check logic
            True

        -- Create edges between nodes with line-of-sight
        edges =
            List.concatMap
                (\node1 ->
                    List.filterMap
                        (\node2 ->
                            if hasLineOfSight node1 node2 then
                                Just (Graph.edge node1 node2)

                            else
                                Nothing
                        )
                        nodes
                )
                nodes
    in
    Graph.fromNodesAndEdges nodes edges

-- updateGraph points currentIndex graph
--      case points of 
--          first :: rest -> 
--              let
--                  newNode = 
                        -- newNode =
                        -- { node = Node (currentIndex + 1) point
                        -- , incoming = IntDict.empty
                        -- , outgoing = IntDict.empty
                        -- }
--              Graph.insert newNode  graph 
--              filterVertices_ first rest 
--          [] ->
--              graph
-- filterVertices_ prev points  accum = 
--     case points of 
--         current :: next :: rest ->
--             if isConvexCorner prev current next then 
--                  -- Skip corner 
--                  filterVertices_ current (next :: rest) accum 
--             else 
--                  filterVertices_ current (next :: rest) (current :: accum )  

--         last :: [] ->
--              isConvexCorner prev last first???
--              current :: acc 
--              filterVertices_


isConvexCorner : Point2d Pixels TopLeftCoordinates -> Point2d Pixels TopLeftCoordinates -> Point2d Pixels TopLeftCoordinates -> Quantity Float (Product Pixels Pixels)
isConvexCorner a b c =
    let
        v1 =
            Vector2d.pixels a b

        v2 =
            Vector2d.pixels b c
    in
    Vector2d.cross v1 v2 
        -- |> Quantity.toFloat 


