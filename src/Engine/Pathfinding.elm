module Engine.Pathfinding exposing (findPath)

{-| Walkbox-constrained pathfinding -- a visibility graph over a room's
walkboxes (`Engine.Walkbox`), searched via `krisajenkins/elm-astar`.
Replaces `src/Pathfinding.elm` (deleted alongside its own never-wired
fixture, `src/WalkAreas.elm`) -- that file only ever extracted concave
vertices, had no edge/visibility logic and no A* call, and was never
imported by anything. See this feature's own plan doc for the full
algorithm writeup and why it deliberately doesn't attempt a real
polygon-boolean-union the way `engines/twp`'s own Clipper-backed merge
does.

**Nodes**: every vertex of every given walkbox, plus `start`/`end`
themselves (each snapped onto the nearest walkbox via `Engine.Walkbox.
clampToWalkable` first, if outside all of them) -- not just concave
vertices, unlike `engines/twp`'s own `PathFinder::createGraph`. That
optimization needs a real merged polygon to be meaningful (a vertex can
be concave in one individual walkbox yet convex in the merged region);
skipping it in favour of "every vertex" is exactly the tradeoff this
feature's plan doc names and accepts, for real room sizes small enough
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

import AStar.Generalised as AStar
import AltMath.Vector2 as Vector2 exposing (Vec2)
import Dict exposing (Dict)
import Engine.Walkbox as Walkbox exposing (ParsedWalkbox)
import Set exposing (Set)


{-| `Vec2` in, `Vec2` out -- `elm-astar`'s own generalised graph types never
escape this module, matching `Engine.Walkbox`'s own "no unit-typed/library
type in a public signature" rule.

`[]` walkboxes (a room with none defined/authored yet) deliberately skips
pathfinding entirely and returns `[ end ]` -- a direct line, exactly
today's pre-pathfinding behaviour -- rather than treating "no data" as
"nothing is walkable." A genuinely unreachable target (no visibility path
exists at all between the graph `start` clamps onto and the one `end`
clamps onto) falls back the same way: `[ clampedEnd ]`, so an actor always
ends up moving somewhere sensible instead of silently not moving at all.

The returned list never includes `start` itself (only the legs still left
to walk, ending at the -- possibly clamped -- `end`) -- `[]` means "already
there," not "walk nowhere."
-}
findPath : List ParsedWalkbox -> Vec2 -> Vec2 -> List Vec2
findPath walkboxes start end =
    if List.isEmpty walkboxes then
        [ end ]

    else
        let
            clampedStart =
                Walkbox.clampToWalkable start walkboxes

            clampedEnd =
                Walkbox.clampToWalkable end walkboxes

            nodes : List Vec2
            nodes =
                (clampedStart :: clampedEnd :: List.concatMap .polygon walkboxes)
                    |> List.map toKey
                    |> Set.fromList
                    |> Set.toList
                    |> List.map fromKey

            adjacency : Dict ( Float, Float ) (Set ( Float, Float ))
            adjacency =
                buildAdjacency walkboxes nodes

            neighborsOf : ( Float, Float ) -> Set ( Float, Float )
            neighborsOf key =
                Dict.get key adjacency |> Maybe.withDefault Set.empty

            cost : ( Float, Float ) -> ( Float, Float ) -> Float
            cost a b =
                Vector2.distance (fromKey a) (fromKey b)
        in
        case AStar.findPath cost neighborsOf (toKey clampedStart) (toKey clampedEnd) of
            Just steps ->
                List.map fromKey steps

            Nothing ->
                [ clampedEnd ]


toKey : Vec2 -> ( Float, Float )
toKey v =
    ( v.x, v.y )


fromKey : ( Float, Float ) -> Vec2
fromKey ( x, y ) =
    Vector2.vec2 x y



-- VISIBILITY GRAPH


{-| Every visible-to-each-other node pair, both directions -- built once
per `findPath` call (this codebase's established "recompute per query,
don't cache" precedent, same as `Engine.Scene.scaleAt`/room scaling and
`engines/twp`'s own per-query graph clone), not incrementally maintained.
Visibility is symmetric (`inLineOfSight a b == inLineOfSight b a`, by
construction), so each unordered pair is only tested once.
-}
buildAdjacency : List ParsedWalkbox -> List Vec2 -> Dict ( Float, Float ) (Set ( Float, Float ))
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


{-| Real, ported `PathFinder::inLineOfSight` (`engines/twp/graph.cpp`) --
see this module's own doc for the full citation/reasoning.
-}
inLineOfSight : List ParsedWalkbox -> Vec2 -> Vec2 -> Bool
inLineOfSight walkboxes start to =
    if not (Walkbox.containsAny start walkboxes) || not (Walkbox.containsAny to walkboxes) then
        False

    else if Vector2.distance start to < losEpsilon then
        True

    else if List.any (edgeBlocks start to) (List.concatMap Walkbox.edges walkboxes) then
        False

    else
        Walkbox.containsAny (Vector2.scale 0.5 (Vector2.add start to)) walkboxes


edgeBlocks : Vec2 -> Vec2 -> ( Vec2, Vec2 ) -> Bool
edgeBlocks start to ( v1, v2 ) =
    segmentsCross start to v1 v2
        && (Vector2.distance start (Walkbox.closestPointOnSegment start ( v1, v2 )) > losEpsilon)
        && (Vector2.distance to (Walkbox.closestPointOnSegment to ( v1, v2 )) > losEpsilon)


{-| Real, ported `lineSegmentsCross` (`engines/twp/util.cpp`) -- classic
parametric segment intersection: solve for where segment `a`-`b` and `c`-`d`
cross (`r`/`s`, each in `(0, 1)` for a genuine interior crossing of both
segments), rejecting near-parallel pairs and near-endpoint intersections
via `crossEpsilon` first.
-}
segmentsCross : Vec2 -> Vec2 -> Vec2 -> Vec2 -> Bool
segmentsCross a b c d =
    let
        denominator =
            ((b.x - a.x) * (d.y - c.y)) - ((b.y - a.y) * (d.x - c.x))
    in
    if abs denominator < crossEpsilon then
        False

    else
        let
            numerator1 =
                ((a.y - c.y) * (d.x - c.x)) - ((a.x - c.x) * (d.y - c.y))

            numerator2 =
                ((a.y - c.y) * (b.x - a.x)) - ((a.x - c.x) * (b.y - a.y))
        in
        if abs numerator1 < crossEpsilon || abs numerator2 < crossEpsilon then
            False

        else
            let
                r =
                    numerator1 / denominator

                s =
                    numerator2 / denominator
            in
            r > 0 && r < 1 && s > 0 && s < 1
