module Engine.Pathfinding exposing (findPath)

{-| Walkbox-constrained pathfinding -- a visibility graph over a scene's
walkboxes (`Engine.Walkbox`), searched via a small, self-contained
weighted A* (below, `findPath`'s own private `search`/`relax`/
`cheapestOpen`/`reconstructPath`). Replaces `src/Pathfinding.elm` (deleted
alongside its own never-wired fixture, `src/WalkAreas.elm`) -- that file
only ever extracted concave vertices, had no edge/visibility logic and no
A* call, and was never imported by anything.

**An actor stays inside her own region.** `engines/twp` first merges a
scene's walkboxes with a polygon union (Clipper, `room.cpp`), so walkboxes
that touch become one region and the others stay separate; then
`PathFinder::calculatePath` (`graph.cpp`) paths only inside the region the
actor starts in, snapping a target outside it onto its closest point ("we
don't want the actor to walk in a different walkbox"). That's what keeps
Delores off the Diner's counter and kitchen walkboxes, which don't touch
its main floor, while Sandy and Dave, who start there, stay there. There's
no per-actor switch involved. This module doesn't compute the union: it
only needs which walkboxes connect (`connected`), grouped into the start's
region (`regionOf`), and runs everything below on that region alone.

**Not `krisajenkins/elm-astar` (tried first, then dropped -- a real bug
found and root-caused, not a style preference)**: that package's own
`AStar.Generalised.astar` computes a node's accumulated path cost as
`reconstructPath cameFrom neighbor |> Array.length |> toFloat` --
literally a hop *count*, never actually calling the real cost function it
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

**Nodes**: every vertex of every given walkbox, plus `start`/`end`
themselves (each snapped onto the nearest walkbox via `Engine.Walkbox.
clampToWalkable` first, if outside all of them) -- not just concave
vertices, unlike `engines/twp`'s own `PathFinder::createGraph`. That
optimization needs a real merged polygon to be meaningful (a vertex can
be concave in one individual walkbox yet convex in the merged region);
skipping it in favor of "every vertex" is exactly the tradeoff this
feature's plan doc names and accepts, for real scene sizes small enough
(a few dozen to ~100 nodes) that it's a non-issue for a once-per-walk-click
search.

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
inside *some* walkbox (`Walkbox.containsAny`), the segment's own midpoint
too, and no walkbox edge may block it (crossed, and neither endpoint
within the positional epsilon of that edge -- TWP's own comment: "a
'snapped' endpoint is just a little over the line due to rounding
errors").
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Dict exposing (Dict)
import Engine.Walkbox as Walkbox exposing (Walkbox)
import List.Extra as List
import Set exposing (Set)


{-| `Vec2` in, `Vec2` out -- `elm-astar`'s own generalised graph types never
escape this module, matching `Engine.Walkbox`'s own "no unit-typed/library
type in a public signature" rule.

`[]` walkboxes (a scene with none defined/authored yet) deliberately skips
pathfinding entirely and returns `[ end ]` -- a direct line, exactly
today's pre-pathfinding behavior -- rather than treating "no data" as
"nothing is walkable."

Otherwise only the start's own region counts (`regionOf`, see this
module's doc): `start` and `end` are clamped into it, so a target in
another region lands on the closest point of this one, and the path never
leaves it. If no path exists even so, the result is `[]`, don't move, as
TWP returns an empty path: never a straight line through a wall.

The returned list never includes `start` itself (only the legs still left
to walk, ending at the -- possibly clamped -- `end`) -- `[]` means "already
there," not "walk nowhere."
-}
findPath : List Walkbox -> Vec2 -> Vec2 -> List Vec2
findPath walkboxes start end =
    if List.isEmpty walkboxes then
        [ end ]

    else
        let
            region =
                regionOf start walkboxes

            clampedStart =
                Walkbox.clampToWalkable start region

            clampedEnd =
                Walkbox.clampToWalkable end region

            nodes : List Vec2
            nodes =
                (clampedStart :: clampedEnd :: List.concatMap .polygon region)
                    |> List.map toKey
                    |> Set.fromList
                    |> Set.toList
                    |> List.map fromKey

            adjacency : Dict ( Float, Float ) (Set ( Float, Float ))
            adjacency =
                buildAdjacency region nodes

            neighborsOf : ( Float, Float ) -> Set ( Float, Float )
            neighborsOf key =
                Dict.get key adjacency |> Maybe.withDefault Set.empty

            cost : ( Float, Float ) -> ( Float, Float ) -> Float
            cost a b =
                Vector2.distance (fromKey a) (fromKey b)
        in
        case aStarFindPath cost neighborsOf (toKey clampedStart) (toKey clampedEnd) of
            Just steps ->
                List.map fromKey steps

            Nothing ->
                []



-- REGIONS


{-| The walkboxes of the region `point` is in: the walkbox containing it,
or, if none does, the one whose edge is closest to it (TWP's own choice in
`PathFinder::calculatePath`), plus every walkbox connected to it, directly
or through others (`connected`). In the scene's own order.
-}
regionOf : Vec2 -> List Walkbox -> List Walkbox
regionOf point walkboxes =
    let
        indexed =
            List.indexedMap Tuple.pair walkboxes

        distanceTo ( _, walkbox ) =
            if Walkbox.contains point walkbox then
                0

            else
                Walkbox.edges walkbox
                    |> List.map (Walkbox.closestPointOnSegment point >> Vector2.distance point)
                    |> List.minimum
                    |> Maybe.withDefault (1 / 0)

        grow reached frontier =
            case frontier of
                [] ->
                    reached

                ( index, walkbox ) :: rest ->
                    let
                        new =
                            List.filter
                                (\( otherIndex, other ) -> not (Set.member otherIndex reached) && connected walkbox other)
                                indexed
                    in
                    grow
                        (List.foldl (\( newIndex, _ ) acc -> Set.insert newIndex acc) reached new)
                        (rest ++ new)
    in
    case List.minimumBy distanceTo indexed of
        Just (( seedIndex, _ ) as seed) ->
            let
                members =
                    grow (Set.singleton seedIndex) [ seed ]
            in
            List.filterMap
                (\( index, walkbox ) ->
                    if Set.member index members then
                        Just walkbox

                    else
                        Nothing
                )
                indexed

        Nothing ->
            []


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



-- VISIBILITY GRAPH


{-| Every visible-to-each-other node pair, both directions -- built once
per `findPath` call (this codebase's established "recompute per query,
don't cache" precedent, same as `Engine.Scene.scaleAt`/scene scaling and
`engines/twp`'s own per-query graph clone), not incrementally maintained.
Visibility is symmetric (`inLineOfSight a b == inLineOfSight b a`, by
construction), so each unordered pair is only tested once.
-}
buildAdjacency : List Walkbox -> List Vec2 -> Dict ( Float, Float ) (Set ( Float, Float ))
buildAdjacency walkboxes nodes =
    uniquePairs nodes
        |> List.foldl
            (\( a, b ) acc ->
                if inLineOfSight walkboxes a b then
                    acc |> addEdge (toKey a) (toKey b) |> addEdge (toKey b) (toKey a)

                else
                    acc
            )
            Dict.empty


addEdge : ( Float, Float ) -> ( Float, Float ) -> Dict ( Float, Float ) (Set ( Float, Float )) -> Dict ( Float, Float ) (Set ( Float, Float ))
addEdge from to dict =
    Dict.update from
        (\existing -> Just (Set.insert to (Maybe.withDefault Set.empty existing)))
        dict


uniquePairs : List a -> List ( a, a )
uniquePairs list =
    case list of
        [] ->
            []

        x :: rest ->
            List.map (Tuple.pair x) rest ++ uniquePairs rest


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
*any* edge crossing genuinely means leaving the walkable region -- there
are no "internal seam" edges left once separate walkboxes are unioned
into one shape. This module deliberately skips that union (see this
module's own doc), which means two *separate* walkboxes that happen to
share a real boundary (confirmed against `Diner.json`: `walkbox1`'s own
`(3,127)-(466,127)` edge is *also* `walkbox4`'s own top edge, the whole
width of the scene) still carry that shared edge as one of their own real
edges each -- naively blocking on *any* crossing would treat crossing
from one walkable box straight into its immediate walkable neighbor as
if it left the walkable region entirely. Confirmed as a real, live bug
this way: a click routed all the way through a far corner vertex instead
of cutting directly across that shared boundary, because every "tooth"
vertex near the direct line had its own straight shot to the target
blocked by this exact edge.

The fix: a crossing only really blocks if stepping a little further past
it, continuing in the same direction, lands *outside every walkbox* --
i.e. the crossing is a genuine boundary of the walkable union, not an
internal seam between two walkboxes that are both walkable. `losEpsilon`
covers the "snapped shared vertex" case exactly like TWP's own version
(no need to walk past a crossing that's already right at `start`/`to`
themselves).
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
                    justPast =
                        Vector2.add intersection (Vector2.scale pastCrossingStep (Vector2.normalize (Vector2.sub to start)))
                in
                -- Strictly: a point this close past a wall can still be within
                -- `contains`' own tolerance of it, and must not count as walkable.
                not (Walkbox.containsAnyStrictly justPast walkboxes)


{-| World units to step past a crossing, continuing in the segment's own
direction, before re-checking containment (`edgeBlocks`) -- small enough
to stay well short of any real obstacle a genuine block should catch (the
narrowest real gaps in this codebase's own scene data, e.g. a stool-leg
notch, are still several units wide), comfortably larger than the
floating-point noise `losEpsilon`/`crossEpsilon` already guard against.
-}
pastCrossingStep : Float
pastCrossingStep =
    1.0


{-| Ported from `lineSegmentsCross` (`engines/twp/util.cpp`), generalized
to return the actual intersection point (`edgeBlocks` needs it now, to
check what's just past the crossing) rather than only a boolean -- same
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


{-| Textbook A*: repeatedly expand the open node with the lowest `gScore +
heuristic` (`cheapestOpen`), relaxing every neighbor's own `gScore`
against the real edge cost to reach it (`relax`) -- not TWP's own, nor
`elm-astar`'s, just the standard algorithm, since neither of those was the
part that needed porting or replacing here. `costFn` doubles as both the
real edge-weight function (`relax`) and the heuristic (`cheapestOpen`,
applied as `costFn node goal`) -- valid since it's already a real
Euclidean distance (`Engine.Pathfinding.findPath`'s own `cost`), which
never overestimates the true shortest remaining distance through the
graph, the one condition A*'s own optimality guarantee actually needs.
-}
aStarFindPath : (comparable -> comparable -> Float) -> (comparable -> Set comparable) -> comparable -> comparable -> Maybe (List comparable)
aStarFindPath costFn moveFn start goal =
    search costFn moveFn goal
        { openSet = Set.singleton start
        , cameFrom = Dict.empty
        , gScore = Dict.singleton start 0
        }


search : (comparable -> comparable -> Float) -> (comparable -> Set comparable) -> comparable -> SearchModel comparable -> Maybe (List comparable)
search costFn moveFn goal model =
    cheapestOpen (\node -> costFn node goal) model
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
                    search costFn
                        moveFn
                        goal
                        (Set.foldl (relax costFn current currentG) modelWithoutCurrent (moveFn current))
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


relax : (comparable -> comparable -> Float) -> comparable -> Float -> comparable -> SearchModel comparable -> SearchModel comparable
relax costFn current currentG neighbor model =
    let
        tentativeG =
            currentG + costFn current neighbor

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
