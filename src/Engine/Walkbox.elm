module Engine.Walkbox exposing
    ( Walkbox
    , ParsedWalkbox
    , codec
    , parse
    , contains
    , containsAny
    , clampToWalkable
    , visible
    , edges
    , closestPointOnSegment
    )

{-| A room's walkable-floor polygons -- the geometry `design/Room
Functions.md`'s `walkboxHidden`/`clampInWalkbox` and `design/Actor
Functions.md`'s `actorUseWalkboxSet` all ultimately operate on, and the
input `Engine.Pathfinding`'s visibility graph is built from.

Two shapes, matching how `Engine.Scene.scaling`/`Engine.Scene.parseScaling`
already split "raw JSON-decoded" from "usable geometry": `Walkbox` is the
raw form (`polygon` still a semicolon-separated `"(x,y);(x,y);..."` string,
same DeloresDev encoding `Engine.Scene`'s own doc already describes for
`walkboxes[].polygon`), `ParsedWalkbox` is what `parse` turns it into --
real points, already flipped into this codebase's own top-down convention
(see `parse`'s own doc).

**`elm-geometry` (`Polygon2d`/`Point2d`) is used internally here for
`contains`, and nowhere else in this module or exposed to any caller** --
every public signature stays plain `Vec2` (`AltMath.Vector2`), the same
convention every other engine module already follows (`Engine.Scale`,
`Engine.Geometry.Rect`, `Engine.Direction` are all plain records/floats
too). `clampToWalkable` deliberately doesn't reach for `elm-geometry` at
all -- closest-point-on-segment is a few lines of ordinary vector algebra
over `AltMath.Vector2`, not worth a unit-typed round-trip.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Codec exposing (Codec)
import List.Extra as List
import Pixels exposing (Pixels)
import Point2d exposing (Point2d)
import Polygon2d exposing (Polygon2d)
import Set exposing (Set)


{-| The raw, JSON-decoded form -- `polygon` is still DeloresDev's own
`"(x,y);(x,y);..."` string blob, unparsed, matching `Engine.Scene`'s own
established "keep raw here, parse on demand" precedent for `scaling`
(parsing needs `roomHeight`, a sibling field on `Scene` not available
inside this codec). `name` is genuinely optional in the real source too --
confirmed directly against `BookStore.wimpy`: only the handful of
walkboxes `walkboxHidden(...)` actually toggles (its stacked-ladder
segments, a "backroom" cutoff) carry one; most walkboxes in most rooms
have none.
-}
type alias Walkbox =
    { name : Maybe String
    , polygon : String
    }


{-| One ordinary `Codec.object` chain, matching every other codec in this
codebase -- see `Engine.Scene.walkboxCodec`'s own former shape, identical
but for this module's added `name`.
-}
codec : Codec Walkbox
codec =
    Codec.object Walkbox
        |> Codec.optionalField "name" .name Codec.string
        |> Codec.field "polygon" .polygon Codec.string
        |> Codec.buildObject


{-| The parsed, operational form every other function in this module (and
`Engine.Pathfinding`) actually works with -- `polygon` is real points, in
this codebase's own top-down/screen-space convention (`Actor.position`'s
own convention, matching everywhere else in this codebase, e.g.
`Engine.Scene.objectPositionY`).

**No Y-flip happens here anymore** -- it used to (`roomHeight - y`,
mirroring `Engine.Scene.parseScaling`'s own still-runtime flip), but real
`.wimpy`-derived walkbox strings are raw, floor-up coordinates, and
flipping them on every single `parse` call (every walk, every debug-overlay
render) was solved once and then paid for repeatedly. `scripts/
convert_wimpy.py` now normalizes each point into this same top-down
convention *once*, at conversion time, using the room's own real height --
`Diner.json`/`Bank.json`/`AStreet.json`/`MainStreet.json`'s own
`walkboxes[].polygon` strings are already top-down as committed. A `.json`
scene asset converted before this change would need reconverting; there
is no live fallback here that detects and flips an unconverted, still-raw
file -- this parser trusts the convention its own JSON files are supposed
to already be in, the same trust every other already-decoded field here
extends.
-}
parse : Walkbox -> ParsedWalkbox
parse walkbox =
    { name = walkbox.name
    , polygon = parsePolygonPoints walkbox.polygon
    }


type alias ParsedWalkbox =
    { name : Maybe String
    , polygon : List Vec2
    }


parsePolygonPoints : String -> List Vec2
parsePolygonPoints polygon =
    polygon
        |> String.split ";"
        |> List.filterMap parsePoint


parsePoint : String -> Maybe Vec2
parsePoint raw =
    case
        raw
            |> String.trim
            |> String.dropLeft 1
            |> String.dropRight 1
            |> String.split ","
    of
        [ xStr, yStr ] ->
            Maybe.map2 Vector2.vec2 (String.toFloat xStr) (String.toFloat yStr)

        _ ->
            Nothing


{-| Is `point` inside this one walkbox -- the real point-in-polygon test,
via `elm-geometry`'s own `Polygon2d.contains` rather than hand-rolled
ray-casting/cross-product math. A degenerate polygon (fewer than 3 real
points, structurally shouldn't happen with real data but not worth a
crash over) contains nothing.
-}
contains : Vec2 -> ParsedWalkbox -> Bool
contains point walkbox =
    case toPolygon2d walkbox.polygon of
        Just polygon ->
            Polygon2d.contains (toPoint2d point) polygon

        Nothing ->
            False


{-| Is `point` walkable at all -- inside *any* of a room's walkboxes. This
is the implicit "union" this module relies on instead of a real geometric
merge (a full polygon-boolean-union, the way the real `engines/twp` engine
does via its bundled Clipper library, is real, intricate geometry this
codebase doesn't need for real DeloresDev room shapes -- see this
feature's own plan doc for the full reasoning and its one named
limitation).
-}
containsAny : Vec2 -> List ParsedWalkbox -> Bool
containsAny point walkboxes =
    List.any (contains point) walkboxes


{-| The closest walkable point to `point` -- `point` itself if it's
already inside some walkbox, otherwise the nearest point lying on any
walkbox's own boundary edge (ordinary closest-point-on-segment algebra,
mirroring what `engines/twp`'s own `Walkbox::getClosestPointOnEdge` does,
just over plain `Vec2`s rather than reaching for `elm-geometry` here too).
`[]` (no walkboxes at all) returns `point` unchanged -- structural, no
crash, same "no real data, no visual change" fallback `Engine.Scene.scaleAt`
already follows for its own no-curve case.
-}
clampToWalkable : Vec2 -> List ParsedWalkbox -> Vec2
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
visible : Set String -> List ParsedWalkbox -> List ParsedWalkbox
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
a walkbox's own polygon string never repeats its first point at the end
(confirmed against every real room's real data), so this closes the loop
itself rather than assuming the input already does.
-}
edges : ParsedWalkbox -> List ( Vec2, Vec2 )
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
