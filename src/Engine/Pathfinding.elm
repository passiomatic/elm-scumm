module Engine.Pathfinding exposing (Region, closestReachable, findPath, regions)

{-| Walkbox-constrained pathfinding -- a visibility graph over a scene's
walkboxes (`Engine.Walkbox`), searched via a small, self-contained
weighted A\* (below, `findPath`'s own private `search`/`relax`/
`cheapestOpen`/`reconstructPath`). Replaces `src/Pathfinding.elm` (deleted
alongside its own never-wired fixture, `src/WalkAreas.elm`) -- that file
only ever extracted concave vertices, had no edge/visibility logic and no
A\* call, and was never imported by anything.

**An actor stays inside her own region.** `engines/twp` first merges a
scene's walkboxes with a polygon union (Clipper, `room.cpp`), so walkboxes
that touch become one region and the others stay separate; then
`PathFinder::calculatePath` (`graph.cpp`) paths only inside the region the
actor starts in, snapping a target outside it onto its closest point ("we
don't want the actor to walk in a different walkbox"). That's what keeps
Delores off the Diner's counter and kitchen walkboxes, which don't touch
its main floor, while Sandy and Dave, who start there, stay there. There's
no per-actor switch involved. This module doesn't compute the union: it
only needs which walkboxes connect (`connected`), grouped into regions
(`regions`), and paths inside the start's region alone (`regionOf`).

**Built once per scene, like TWP's.** TWP builds its graph once
(`PathFinder::createGraph`, kept until the walkboxes change), and each
walk adds only its start and destination to a copy of it
(`PathFinder::calculatePath`). Here `regions` builds every region's graph
when the scene loads (`Engine.Scene`'s `walkRegions`), and `findPath` adds
the start and the destination (`addPoint`). Rebuilding the whole graph on
every walk took about 300 ms on MainStreet's 166 points
(`benchmarks/time-walks.mjs`): a visible hitch on every click.

**The graph is `elm-community/graph`'s** (`Graph Vec2 Float`: a node per
point, an edge per pair of points that see each other, labeled with the
distance). It has no weighted search, only breadth- and depth-first
traversals, so the A\* below stays.

**Not `krisajenkins/elm-astar` (tried first, then dropped -- a real bug
found and root-caused, not a style preference)**: that package's own
`AStar.Generalised.astar` computes a node's accumulated path cost as
`reconstructPath cameFrom neighbor |> Array.length |> toFloat` --
literally a hop _count_, never actually calling the real cost function it
takes as a parameter for that purpose (only used once, as the heuristic,
in `cheapestOpen`). Fine for its own advertised use case (a uniform-cost
grid, where hop count and real distance are proportional), silently wrong
for a visibility graph like this one, whose edges vary hugely in real
length -- it will happily prefer a single long "shortcut" edge over a
much shorter multi-hop route hugging a scene's real boundary, since hop
count, not distance, is what it's actually minimizing. Confirmed directly
against real Diner data: a click across the scene produced exactly this --
a long diagonal via a distant corner instead of the genuinely shorter
route along the counter's own jagged edge. The package is also
unmaintained (last published 2018, no newer version exists). The search
below is the textbook fix: real accumulated distance (`gScore`), not hop
count, everywhere a cost is tracked.

**Nodes**: every vertex of every walkbox in the region, plus, per walk,
`start`/`end` themselves (each snapped onto the nearest walkbox via
`Engine.Walkbox.clampToWalkable` first, if outside all of them) -- not
just concave vertices, unlike `engines/twp`'s own
`PathFinder::createGraph`. That optimization needs a real merged polygon
to be meaningful (a vertex can be concave in one individual walkbox yet
convex in the merged region), so every vertex it is.

**Edges**: a line-of-sight test between every node pair, ported directly
from the real `engines/twp` engine's own `PathFinder::inLineOfSight`
(`graph.cpp`) -- not a from-scratch invention, and not `elm-geometry`'s
`LineSegment2d.intersectionPoint` either, once the real function turned
out to lean on two specific numeric tolerances (a `1e-3` epsilon on the
segment-crossing parameters, `lineSegmentsCross`'s own guard against a
near-zero denominator/numerator; a `0.5`-unit positional epsilon so a
"snapped" shared vertex between two adjacent walkboxes doesn't spuriously
block its own edge) that a generic library call wouldn't reproduce.
Ported with the same two tolerances, same shape: both endpoints must be
inside _some_ walkbox (`Walkbox.containsAny`), the segment's own midpoint
too, and no walkbox edge may block it (crossed, and neither endpoint
within the positional epsilon of that edge -- TWP's own comment: "a
'snapped' endpoint is just a little over the line due to rounding
errors").

-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Dict exposing (Dict)
import Engine.Walkbox as Walkbox exposing (Walkbox)
import Graph exposing (Graph, NodeId)
import Graph.Tree
import IntDict
import List.Extra as List
import Set exposing (Set)


{-| A group of walkboxes that connect (`connected`), in the scene's
order, and its visibility graph: a node per walkbox point, labeled with
the point, and an edge both ways between two points that see each other
(`inLineOfSight`), labeled with the distance between them.
-}
type alias Region =
    { walkboxes : List Walkbox
    , graph : Graph Vec2 Float
    }


{-| The path from `start` to `end` through the scene's `regions`, as
`Vec2`s -- `elm-community/graph`'s node ids never leave this module.

No regions (a scene with no walkboxes, or an actor that ignores them)
skips pathfinding entirely and returns `[ end ]`, a straight line, rather
than treating "no data" as "nothing is walkable."

Otherwise only the start's own region counts (`regionOf`, see this
module's doc): `start` and `end` are clamped into it (`end` by
`closestReachable`), so a target in
another region lands on the closest point of this one, and the path never
leaves it. If no path exists even so, the result is `[]`, don't move, as
TWP returns an empty path: never a straight line through a wall.

The returned list never includes `start` itself (only the legs still left
to walk, ending at the -- possibly clamped -- `end`) -- `[]` means "already
there," not "walk nowhere."

-}
findPath : List Region -> Vec2 -> Vec2 -> List Vec2
findPath sceneRegions start end =
    case regionOf start sceneRegions of
        Nothing ->
            [ end ]

        Just region_ ->
            let
                clampedStart =
                    Walkbox.clampToWalkable start region_.walkboxes

                clampedEnd =
                    closestReachable sceneRegions start end

                ( startId, withStart ) =
                    addPoint region_.walkboxes clampedStart region_.graph

                ( endId, graph ) =
                    addPoint region_.walkboxes clampedEnd withStart

                position : NodeId -> Vec2
                position id =
                    Graph.get id graph
                        |> Maybe.map (.node >> .label)
                        |> Maybe.withDefault clampedEnd

                neighbors : NodeId -> List ( NodeId, Float )
                neighbors id =
                    Graph.get id graph
                        |> Maybe.map (.outgoing >> IntDict.toList)
                        |> Maybe.withDefault []
            in
            case aStarFindPath neighbors (\id -> Vector2.distance (position id) clampedEnd) startId endId of
                Just steps ->
                    List.map position steps

                Nothing ->
                    []


{-| Where a walk from `from` to `to` ends: `to` itself if it's in the
region `from` is in (`regionOf`), else the closest point of that region's
walkboxes, as `findPath` clamps its destination. `to` when there are no
regions.
-}
closestReachable : List Region -> Vec2 -> Vec2 -> Vec2
closestReachable sceneRegions from to =
    case regionOf from sceneRegions of
        Just region_ ->
            Walkbox.clampToWalkable to region_.walkboxes

        Nothing ->
            to


{-| Adds `point` to `graph`, with an edge both ways to every node it sees:
TWP's `PathFinder::calculatePath` adding a walk's start and destination
to its copy of the graph. A point already in the graph (a walk from or to
a walkbox corner, or a destination equal to the start) is that node.
-}
addPoint : List Walkbox -> Vec2 -> Graph Vec2 Float -> ( NodeId, Graph Vec2 Float )
addPoint walkboxes point graph =
    case List.find (\node -> node.label == point) (Graph.nodes graph) of
        Just node ->
            ( node.id, graph )

        Nothing ->
            let
                id =
                    Graph.nodeIdRange graph
                        |> Maybe.map (\( _, highest ) -> highest + 1)
                        |> Maybe.withDefault 0

                seen =
                    Graph.nodes graph
                        |> List.filter (\node -> inLineOfSight walkboxes point node.label)
                        |> List.map (\node -> ( node.id, Vector2.distance point node.label ))
                        |> IntDict.fromList
            in
            ( id, Graph.insert { node = Graph.Node id point, incoming = seen, outgoing = seen } graph )



-- REGIONS


{-| A scene's walkboxes grouped into regions, each with its visibility
graph (`Region`). Built once per scene: everything that doesn't depend on
where a walk starts or ends.

The regions are the connected components of a graph of the walkboxes,
with an edge both ways between two that connect (`connected`), found with
a depth-first forest. They come in the scene's order, each starting from
its first walkbox.

-}
regions : List Walkbox -> List Region
regions walkboxes =
    let
        indexed =
            List.indexedMap Graph.Node walkboxes

        walkboxGraph : Graph Walkbox ()
        walkboxGraph =
            Graph.fromNodesAndEdges indexed
                (List.uniquePairs indexed
                    |> List.filter (\( a, b ) -> connected a.label b.label)
                    |> List.concatMap (\( a, b ) -> [ Graph.Edge a.id b.id (), Graph.Edge b.id a.id () ])
                )
    in
    Graph.dfsForest (Graph.nodeIds walkboxGraph) walkboxGraph
        |> List.map
            (Graph.Tree.preOrderList
                >> List.map .node
                >> List.sortBy .id
                >> List.map .label
                >> region
            )


{-| One region's visibility graph, over every point of its walkboxes:
TWP's `PathFinder::createGraph`. Visibility is symmetric
(`inLineOfSight a b == inLineOfSight b a`, by construction), so each pair
of points is only tested once.
-}
region : List Walkbox -> Region
region walkboxes =
    let
        nodes =
            List.concatMap .polygon walkboxes
                |> List.map toKey
                |> Set.fromList
                |> Set.toList
                |> List.indexedMap (\id key -> Graph.Node id (fromKey key))

        edges =
            List.uniquePairs nodes
                |> List.filter (\( a, b ) -> inLineOfSight walkboxes a.label b.label)
                |> List.concatMap
                    (\( a, b ) ->
                        let
                            distance =
                                Vector2.distance a.label b.label
                        in
                        [ Graph.Edge a.id b.id distance, Graph.Edge b.id a.id distance ]
                    )
    in
    { walkboxes = walkboxes, graph = Graph.fromNodesAndEdges nodes edges }


{-| The region `point` is in: the one with the walkbox containing it, or,
if none does, the walkbox whose edge is closest to it (TWP's own choice
in `PathFinder::calculatePath`). `Nothing` when there are no regions.
-}
regionOf : Vec2 -> List Region -> Maybe Region
regionOf point sceneRegions =
    let
        distanceTo walkbox =
            if Walkbox.contains point walkbox then
                0

            else
                Walkbox.edges walkbox
                    |> List.map (Walkbox.closestPointOnSegment point >> Vector2.distance point)
                    |> List.minimum
                    |> Maybe.withDefault (1 / 0)
    in
    sceneRegions
        |> List.concatMap (\candidate -> List.map (\walkbox -> ( candidate, distanceTo walkbox )) candidate.walkboxes)
        |> List.minimumBy Tuple.second
        |> Maybe.map Tuple.first


{-| Whether two walkboxes touch or overlap, and so walking from one into
the other is possible: a vertex of one inside the other, or within
`losEpsilon` of its edges (a shared edge, a vertex on a seam), or two of
their edges crossing. This stands in for TWP's polygon union, which merges
connected walkboxes into one region before pathfinding.
-}
connected : Walkbox -> Walkbox -> Bool
connected a b =
    let
        touches from to =
            List.any
                (\vertex ->
                    Walkbox.contains vertex to
                        || List.any (\edge -> Vector2.distance vertex (Walkbox.closestPointOnSegment vertex edge) <= losEpsilon) (Walkbox.edges to)
                )
                from.polygon

        edgesCross =
            List.any
                (\( a1, a2 ) -> List.any (\( b1, b2 ) -> segmentIntersection a1 a2 b1 b2 /= Nothing) (Walkbox.edges b))
                (Walkbox.edges a)
    in
    touches a b || touches b a || edgesCross


toKey : Vec2 -> ( Float, Float )
toKey v =
    ( v.x, v.y )


fromKey : ( Float, Float ) -> Vec2
fromKey ( x, y ) =
    Vector2.vec2 x y



-- LINE OF SIGHT


{-| Positional tolerance (world units) `inLineOfSight` allows a candidate
sight line's own endpoint to sit within a blocking edge before still
letting it through -- ported verbatim from `engines/twp/graph.cpp`'s own
`inLineOfSight`, whose comment explains exactly why: "a 'snapped' endpoint
is just a little over the line due to rounding errors."
-}
losEpsilon : Float
losEpsilon =
    0.5


{-| Numeric tolerance `segmentsCross` uses on its own cross-product-derived
intersection parameters -- ported verbatim from `engines/twp/util.cpp`'s
`lineSegmentsCross`. Guards both a near-parallel (denominator near zero)
segment pair and an intersection landing right at either segment's own
endpoint (a numerator near zero) -- the latter is exactly what keeps two
edges sharing a vertex (e.g. two consecutive vertices of the same walkbox)
from spuriously reporting a "crossing" at that shared point.
-}
crossEpsilon : Float
crossEpsilon =
    1.0e-3


{-| Ported from `PathFinder::inLineOfSight` (`engines/twp/graph.cpp`), with
one real, necessary departure -- see `edgeBlocks`'s own doc for exactly
why TWP's own "any edge crossing blocks" rule doesn't transfer as-is to
this module's own "no real polygon union" design.
-}
inLineOfSight : List Walkbox -> Vec2 -> Vec2 -> Bool
inLineOfSight walkboxes start to =
    if not (Walkbox.containsAny start walkboxes) || not (Walkbox.containsAny to walkboxes) then
        False

    else if Vector2.distance start to < losEpsilon then
        True

    else if List.any (edgeBlocks walkboxes start to) (List.concatMap Walkbox.edges walkboxes) then
        False

    else
        Walkbox.containsAny (Vector2.scale 0.5 (Vector2.add start to)) walkboxes


{-| **Real, necessary departure from TWP's own `inLineOfSight`.** TWP tests
crossings against a real, merged polygon (`Clipper`-unioned first), so
_any_ edge crossing genuinely means leaving the walkable region -- there
are no "internal seam" edges left once separate walkboxes are unioned
into one shape. This module deliberately skips that union (see this
module's own doc), which means two _separate_ walkboxes that happen to
share a real boundary (confirmed against `Diner.json`: `walkbox1`'s own
`(3,127)-(466,127)` edge is _also_ `walkbox4`'s own top edge, the whole
width of the scene) still carry that shared edge as one of their own real
edges each -- naively blocking on _any_ crossing would treat crossing
from one walkable box straight into its immediate walkable neighbor as
if it left the walkable region entirely. Confirmed as a real, live bug
this way: a click routed all the way through a far corner vertex instead
of cutting directly across that shared boundary, because every "tooth"
vertex near the direct line had its own straight shot to the target
blocked by this exact edge.

The fix: a crossing is a seam, and doesn't block, only when there's floor
on both sides of it: a `crossingStep` before it and a `crossingStep` past
it, along the line. Otherwise it's an edge of the floor. Both sides
matter: a line can leave the floor at a corner, which never blocks, and
come back in across an edge, where only the side before the edge is off
the floor. Checking only past the crossing let such lines through: on
every Delores scene, 616 sight lines that TWP's merged outline blocks,
372 of them more than a pixel into an obstacle, up to 27 (MainStreet's
nook at `(1981,124)`; Nickel's door, whose walks cut under a paper stack).
With both sides checked, what's left differs from TWP by less than a
pixel, and the test gives the same answer in both directions, as
`region` assumes. `losEpsilon` covers the "snapped shared vertex" case exactly like
TWP's own version (a crossing right at `start`/`to` never blocks).

-}
edgeBlocks : List Walkbox -> Vec2 -> Vec2 -> ( Vec2, Vec2 ) -> Bool
edgeBlocks walkboxes start to ( v1, v2 ) =
    case segmentIntersection start to v1 v2 of
        Nothing ->
            False

        Just intersection ->
            if Vector2.distance start intersection <= losEpsilon || Vector2.distance to intersection <= losEpsilon then
                False

            else
                let
                    step =
                        Vector2.scale crossingStep (Vector2.normalize (Vector2.sub to start))
                in
                -- Strictly: a point this close to an edge can still be within
                -- `contains`' own tolerance of it, and must not count as floor.
                not (Walkbox.containsAnyStrictly (Vector2.sub intersection step) walkboxes)
                    || not (Walkbox.containsAnyStrictly (Vector2.add intersection step) walkboxes)


{-| World units to step to either side of a crossing, along the line,
before checking for floor there (`edgeBlocks`) -- small enough to stay
well short of any real obstacle a genuine block should catch (the
narrowest real gaps in this codebase's own scene data, e.g. a stool-leg
notch, are still several units wide), comfortably larger than the
floating-point noise `losEpsilon`/`crossEpsilon` already guard against.
-}
crossingStep : Float
crossingStep =
    1.0


{-| Ported from `lineSegmentsCross` (`engines/twp/util.cpp`), generalized
to return the actual intersection point (`edgeBlocks` needs it now, to
check what's on either side of the crossing) rather than only a boolean -- same
classic parametric-segment-intersection math, same two epsilons, same
`(0, 1)`-exclusive `r`/`s` requirement for a genuine interior crossing of
both segments.
-}
segmentIntersection : Vec2 -> Vec2 -> Vec2 -> Vec2 -> Maybe Vec2
segmentIntersection a b c d =
    let
        denominator =
            ((b.x - a.x) * (d.y - c.y)) - ((b.y - a.y) * (d.x - c.x))
    in
    if abs denominator < crossEpsilon then
        Nothing

    else
        let
            numerator1 =
                ((a.y - c.y) * (d.x - c.x)) - ((a.x - c.x) * (d.y - c.y))

            numerator2 =
                ((a.y - c.y) * (b.x - a.x)) - ((a.x - c.x) * (b.y - a.y))
        in
        if abs numerator1 < crossEpsilon || abs numerator2 < crossEpsilon then
            Nothing

        else
            let
                r =
                    numerator1 / denominator

                s =
                    numerator2 / denominator
            in
            if r > 0 && r < 1 && s > 0 && s < 1 then
                Just (Vector2.add a (Vector2.scale r (Vector2.sub b a)))

            else
                Nothing



-- WEIGHTED A* -- see this module's own doc for why this exists instead of
-- reaching for a package.


type alias SearchModel comparable =
    { openSet : Set comparable
    , cameFrom : Dict comparable comparable

    {- Real accumulated distance from `start` to this node along the best
       path found *so far* -- the whole point of writing this ourselves:
       `krisajenkins/elm-astar` tracks a hop *count* here instead, which is
       exactly the bug this replaces.
    -}
    , gScore : Dict comparable Float
    }


{-| Textbook A\_: repeatedly expand the open node with the lowest `gScore +
heuristic` (`cheapestOpen`), relaxing every neighbor's own `gScore`
against the real edge cost to reach it (`relax`) -- not TWP's own, nor
`elm-astar`'s, just the standard algorithm, since neither of those was the
part that needed porting or replacing here. `neighbors` gives each node's
neighbors with the cost of the edge to them (the graph's distance
labels); `heuristic` is the straight-line distance to the goal, which
never overestimates the true shortest remaining distance through the
graph, the one condition A\_'s own optimality guarantee actually needs.
-}
aStarFindPath : (comparable -> List ( comparable, Float )) -> (comparable -> Float) -> comparable -> comparable -> Maybe (List comparable)
aStarFindPath neighbors heuristic start goal =
    search neighbors
        heuristic
        goal
        { openSet = Set.singleton start
        , cameFrom = Dict.empty
        , gScore = Dict.singleton start 0
        }


search : (comparable -> List ( comparable, Float )) -> (comparable -> Float) -> comparable -> SearchModel comparable -> Maybe (List comparable)
search neighbors heuristic goal model =
    cheapestOpen heuristic model
        |> Maybe.andThen
            (\current ->
                if current == goal then
                    Just (reconstructPath model.cameFrom goal)

                else
                    let
                        currentG =
                            Dict.get current model.gScore |> Maybe.withDefault 0

                        modelWithoutCurrent =
                            { model | openSet = Set.remove current model.openSet }
                    in
                    search neighbors
                        heuristic
                        goal
                        (List.foldl (relax current currentG) modelWithoutCurrent (neighbors current))
            )


{-| The open node with the lowest `gScore + heuristic` -- every open node
always has a real `gScore` entry by construction (`relax` only ever adds
a node to `openSet` in the same step it records its `gScore`), so this
never silently drops a real candidate.
-}
cheapestOpen : (comparable -> Float) -> SearchModel comparable -> Maybe comparable
cheapestOpen heuristic model =
    model.openSet
        |> Set.toList
        |> List.filterMap (\node -> Dict.get node model.gScore |> Maybe.map (\g -> ( node, g + heuristic node )))
        |> List.minimumBy Tuple.second
        |> Maybe.map Tuple.first


relax : comparable -> Float -> ( comparable, Float ) -> SearchModel comparable -> SearchModel comparable
relax current currentG ( neighbor, cost ) model =
    let
        tentativeG =
            currentG + cost

        isBetter =
            case Dict.get neighbor model.gScore of
                Nothing ->
                    True

                Just existingG ->
                    tentativeG < existingG
    in
    if isBetter then
        { model
            | cameFrom = Dict.insert neighbor current model.cameFrom
            , gScore = Dict.insert neighbor tentativeG model.gScore
            , openSet = Set.insert neighbor model.openSet
        }

    else
        model


{-| Walks `cameFrom` back from `goal` to `start` (no entry left once it
reaches a node nothing points to, i.e. `start` itself), building the
result in forward order -- `start` itself is never included, matching
`Engine.Pathfinding.findPath`'s own documented "legs still left to walk"
contract.
-}
reconstructPath : Dict comparable comparable -> comparable -> List comparable
reconstructPath cameFrom goal =
    case Dict.get goal cameFrom of
        Nothing ->
            []

        Just previous ->
            reconstructPath cameFrom previous ++ [ goal ]
