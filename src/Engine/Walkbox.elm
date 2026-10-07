module Engine.Walkbox exposing
    ( Walkbox
    , codec
    , contains
    , containsAny
    , containsAnyStrictly
    , clampToWalkable
    , visible
    , edges
    , closestPointOnSegment
    )

{-| A room's walkable-floor polygons -- the geometry `design/Room
Functions.md`'s `walkboxHidden`/`clampInWalkbox` and `design/Actor
Functions.md`'s `actorUseWalkboxSet` all ultimately operate on, and the
input `Engine.Pathfinding`'s visibility graph is built from.

**`polygon` is plain data: a list of `{x, y}` points**, the same shape as
every other point in the scene JSON, decoded with the shared
`AltMath.Vector2.Extra.codec`. `scripts/convert_wimpy.py` (`flip_polygon_y`)
turns DeloresDev's `"(x,y);(x,y);..."` strings into that list and flips
their y into this codebase's top-down convention, once, at conversion
time, so nothing here parses or flips anything.

**`elm-geometry` (`Polygon2d`/`Point2d`) is used internally here for
`containsStrictly`, and nowhere else in this module or exposed to any caller** --
every public signature stays plain `Vec2` (`AltMath.Vector2`), the same
convention every other engine module already follows (`Engine.Scene.Scale`,
`Engine.Geometry.Rect`, `Engine.Direction` are all plain records/floats
too). `clampToWalkable` deliberately doesn't reach for `elm-geometry` at
all -- closest-point-on-segment is a few lines of ordinary vector algebra
over `AltMath.Vector2`, not worth a unit-typed round-trip.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec)
import List.Extra as List
import Pixels exposing (Pixels)
import Point2d exposing (Point2d)
import Polygon2d exposing (Polygon2d)
import Set exposing (Set)


{-| `name` is genuinely optional in the real source too -- confirmed
directly against `BookStore.wimpy`: only the handful of walkboxes
`walkboxHidden(...)` actually toggles (its stacked-ladder segments, a
"backroom" cutoff) carry one; most walkboxes in most rooms have none.
-}
type alias Walkbox =
    { name : Maybe String
    , polygon : List Vec2
    }


codec : Codec Walkbox
codec =
    Codec.object Walkbox
        |> Codec.optionalField "name" .name Codec.string
        |> Codec.field "polygon" .polygon (Codec.list Vector2.codec)
        |> Codec.buildObject


{-| Is `point` inside this one walkbox, or on its boundary -- TWP's
`Walkbox::contains`, whose `toleranceOnOutside` defaults to true
(`room.cpp`, `graph.h`). A point on an edge counts as inside, so a target
`clampToWalkable` snapped onto an edge stays walkable despite rounding.
A degenerate polygon (fewer than 3 points) contains nothing.
-}
contains : Vec2 -> Walkbox -> Bool
contains point walkbox =
    containsStrictly point walkbox || isOnEdge point walkbox


{-| Is `point` strictly inside this one walkbox, with no tolerance on the
boundary -- `elm-geometry`'s own `Polygon2d.contains`. For checks that
must not count a point hugging an edge as inside (`Engine.Pathfinding`'s
`edgeBlocks`, stepping just past a wall).
-}
containsStrictly : Vec2 -> Walkbox -> Bool
containsStrictly point walkbox =
    case toPolygon2d walkbox.polygon of
        Just polygon ->
            Polygon2d.contains (toPoint2d point) polygon

        Nothing ->
            False


{-| TWP's boundary test, from `Walkbox::contains`: `point` is on an edge
when the two distances from it to the edge's ends add up to barely more
than the edge itself, `(d1 + d2)² - length² < 2`. That allows up to about
0.7 px off the middle of an edge, less towards its ends.
-}
isOnEdge : Vec2 -> Walkbox -> Bool
isOnEdge point walkbox =
    List.length walkbox.polygon
        >= 3
        && List.any
            (\( a, b ) ->
                let
                    d1 =
                        Vector2.distance point a

                    d2 =
                        Vector2.distance point b

                    length =
                        Vector2.distance a b
                in
                (d1 + d2) ^ 2 - length ^ 2 < edgeEpsilon
            )
            (edges walkbox)


edgeEpsilon : Float
edgeEpsilon =
    2


{-| Is `point` inside *any* of the given walkboxes. `Engine.Pathfinding`
passes it one region's walkboxes (the ones connected to the actor's start,
its stand-in for `engines/twp`'s polygon union), so "walkable" means
walkable for that actor.
-}
containsAny : Vec2 -> List Walkbox -> Bool
containsAny point walkboxes =
    List.any (contains point) walkboxes


{-| `containsAny` with `containsStrictly`: no tolerance on the boundary.
-}
containsAnyStrictly : Vec2 -> List Walkbox -> Bool
containsAnyStrictly point walkboxes =
    List.any (containsStrictly point) walkboxes


{-| The closest walkable point to `point` -- `point` itself if it's
already inside some walkbox, otherwise the nearest point lying on any
walkbox's own boundary edge (ordinary closest-point-on-segment algebra,
mirroring what `engines/twp`'s own `Walkbox::getClosestPointOnEdge` does,
just over plain `Vec2`s rather than reaching for `elm-geometry` here too).
`[]` (no walkboxes at all) returns `point` unchanged -- structural, no
crash, same "no real data, no visual change" fallback `Engine.Scene.scaleAt`
already follows for its own no-curve case.
-}
clampToWalkable : Vec2 -> List Walkbox -> Vec2
clampToWalkable point walkboxes =
    if containsAny point walkboxes then
        point

    else
        walkboxes
            |> List.concatMap edges
            |> List.map (closestPointOnSegment point)
            |> List.minimumBy (Vector2.distance point)
            |> Maybe.withDefault point


{-| Filters out any walkbox whose `name` is in `hidden` -- `Engine.
Pathfinding` and `containsAny`/`contains` callers alike are expected to run
their room's walkboxes through this first wherever hidden walkboxes should
stop counting (`design/Room Functions.md`'s `walkboxHidden`'s own real
effect). A nameless walkbox can never be hidden this way -- there's nothing
a `walkboxHidden(name, ...)` call could have named it with.
-}
visible : Set String -> List Walkbox -> List Walkbox
visible hidden walkboxes =
    List.filter
        (\walkbox ->
            case walkbox.name of
                Just name ->
                    not (Set.member name hidden)

                Nothing ->
                    True
        )
        walkboxes



-- INTERNAL GEOMETRY HELPERS


toPoint2d : Vec2 -> Point2d Pixels coordinates
toPoint2d v =
    Point2d.pixels v.x v.y


toPolygon2d : List Vec2 -> Maybe (Polygon2d Pixels coordinates)
toPolygon2d points =
    if List.length points < 3 then
        Nothing

    else
        Just (Polygon2d.singleLoop (List.map toPoint2d points))


-- PLAIN-Vec2 GEOMETRY HELPERS -- genuinely public, unlike the elm-geometry
-- pair above: `Engine.Pathfinding`'s own visibility-graph edge test reuses
-- both of these directly (segment-crossing needs every walkbox edge;
-- `inLineOfSight`'s own near-miss tolerance needs distance-to-edge), rather
-- than re-deriving the same wraparound-pairing/closest-point math twice.


{-| Consecutive vertex pairs, wrapping the last point back to the first --
a walkbox's own polygon never repeats its first point at the end
(confirmed against every real room's real data), so this closes the loop
itself rather than assuming the input already does.
-}
edges : Walkbox -> List ( Vec2, Vec2 )
edges walkbox =
    case walkbox.polygon of
        [] ->
            []

        first :: _ ->
            List.map2 Tuple.pair walkbox.polygon (List.drop 1 walkbox.polygon ++ [ first ])


{-| The point on segment `(a, b)` closest to `point` -- project `point`
onto the line through `a`/`b`, clamp the projection parameter to `[0, 1]`
so the result never leaves the segment itself. A zero-length edge (a
polygon with two consecutive identical points -- real data has these, e.g.
`AStreet.json`'s own walkboxes) degenerates to `a` rather than dividing by
zero.
-}
closestPointOnSegment : Vec2 -> ( Vec2, Vec2 ) -> Vec2
closestPointOnSegment point ( a, b ) =
    let
        ab =
            Vector2.sub b a

        abLengthSquared =
            Vector2.dot ab ab
    in
    if abLengthSquared == 0 then
        a

    else
        let
            t =
                (Vector2.dot (Vector2.sub point a) ab / abLengthSquared) |> clamp 0 1
        in
        Vector2.add a (Vector2.scale t ab)
