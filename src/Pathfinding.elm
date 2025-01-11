module Pathfinding exposing (..)

{-| Process to build the graph:

  - Create a graph node for each concave vertex of the polygon. If the polygon has holes, also include the convex vertices of the hole polygons.
  - Run a line-of-sight algorithm between each pair of graph nodes and link those which are in direct line-of-sight from each other.

<https://www.david-gouveia.com/pathfinding-on-a-2d-polygonal-map>

-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Graph exposing (Graph, Node, NodeContext)
import IntDict exposing (IntDict)


type alias WalkPath =
    { outerLoop : List Vec2
    , innerLoop : List Vec2
    }


build : List ( Int, Vec2 ) -> Graph Vec2 () -> Graph Vec2 ()
build points graph =
    case points of
        first :: rest ->
            let
                newNode =
                    makeNode first
            in
            Graph.insert newNode graph

        --  filterVertices_ first rest
        [] ->
            graph


makeNode : ( Int, Vec2 ) -> NodeContext Vec2 ()
makeNode ( id, label ) =
    { node = Node id label
    , incoming = IntDict.empty
    , outgoing = IntDict.empty
    }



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
