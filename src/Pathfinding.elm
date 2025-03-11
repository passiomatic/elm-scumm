module Pathfinding exposing (..)

{-| Process to build the graph:

  - Create a graph node for each concave vertex of the polygon. If the polygon has holes, also include the convex vertices of the hole polygons.
  - Run a line-of-sight algorithm between each pair of graph nodes and link those which are in direct line-of-sight from each other.

<https://www.david-gouveia.com/pathfinding-on-a-2d-polygonal-map>

-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Graph exposing (Graph, Node, NodeContext)
import IntDict exposing (IntDict)
import List.Extra as List


type alias WalkPath =
    { outerLoop : List ( Int, Vec2 )

    -- @@TODO Turn into a list of lists
    , innerLoop : List ( Int, Vec2 )
    }


build : List ( Int, Vec2 ) -> Graph Vec2 () -> Graph Vec2 ()
build points graph =
    case ( List.head points, List.last points ) of
        ( Just first, Just last ) ->
            let
                -- Connect start with end point and vice versa: a,b,c,d --> d,a,b,c,d,a
                newPoints =
                    List.concat [ [ last ], points, [ first ] ]

                -- Group three points at time: [d,a,b], [a,b,c], [b,c,d], [c,d,a]
                pointGroups =
                    List.groupsOfWithStep 3 1 newPoints
            in
            List.foldl
                (\group accum ->
                    case group of
                        prev :: current :: next :: [] ->
                            if isConcave (Tuple.second prev) (Tuple.second current) (Tuple.second next) then
                                Graph.insert (makeNode (Debug.log "added" current)) accum

                            else
                                -- Skip corner
                                accum

                        _ ->
                            Debug.log "Cannot extract 3 points" accum
                )
                graph
                pointGroups

        _ ->
            Debug.log "Cannot extract head or tail points" Graph.empty



buildInner : List ( Int, Vec2 ) -> Graph Vec2 () -> Graph Vec2 ()
buildInner points graph =
    case ( List.head points, List.last points ) of
        ( Just first, Just last ) ->
            let
                -- Connect start with end point and vice versa: a,b,c,d --> d,a,b,c,d,a
                newPoints =
                    List.concat [ [ last ], points, [ first ] ]

                -- Group three points at time: [d,a,b], [a,b,c], [b,c,d], [c,d,a]
                pointGroups =
                    List.groupsOfWithStep 3 1 newPoints
            in
            List.foldl
                (\group accum ->
                    case group of
                        prev :: current :: next :: [] ->
                            if not (isConcave (Tuple.second prev) (Tuple.second current) (Tuple.second next)) then
                                Graph.insert (makeNode (Debug.log "added" current)) accum

                            else
                                -- Skip corner
                                accum

                        _ ->
                            Debug.log "Cannot extract 3 points" accum
                )
                graph
                pointGroups

        _ ->
            Debug.log "Cannot extract head or tail points" Graph.empty


makeNode : ( Int, Vec2 ) -> NodeContext Vec2 ()
makeNode ( id, label ) =
    { node = Node id label
    , incoming = IntDict.empty
    , outgoing = IntDict.empty
    }




isConcave : Vec2 -> Vec2 -> Vec2 -> Bool
isConcave prev current next =
    let
        left =
            Vector2.sub current prev

        right =
            Vector2.sub next current
    in
    (Debug.log "s-area" <| Vector2.perpDot left right) < 0
