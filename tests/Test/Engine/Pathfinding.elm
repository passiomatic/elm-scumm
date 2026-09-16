module Test.Engine.Pathfinding exposing (suite)

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Engine.Pathfinding as Pathfinding
import Engine.Walkbox exposing (ParsedWalkbox)
import Expect
import Test exposing (Test, describe, test)


{-| A single, open 100x100 floor -- nothing to route around, so any two
points inside it should always have a direct line of sight.
-}
openRoom : List ParsedWalkbox
openRoom =
    [ { name = Nothing
      , polygon = [ Vec2 0 0, Vec2 100 0, Vec2 100 100, Vec2 0 100 ]
      }
    ]


{-| Four strips tiling a "picture frame" around a real, unwalkable hole at
`(30,30)`-`(70,70)` -- the direct straight line between a point in the
bottom strip and a point in the top strip cuts right through that hole, so
a real path has to detour around it via the left or right strip.
-}
frameRoom : List ParsedWalkbox
frameRoom =
    [ { name = Nothing, polygon = [ Vec2 0 0, Vec2 100 0, Vec2 100 30, Vec2 0 30 ] } -- bottom
    , { name = Nothing, polygon = [ Vec2 0 70, Vec2 100 70, Vec2 100 100, Vec2 0 100 ] } -- top
    , { name = Nothing, polygon = [ Vec2 0 30, Vec2 30 30, Vec2 30 70, Vec2 0 70 ] } -- left
    , { name = Nothing, polygon = [ Vec2 70 30, Vec2 100 30, Vec2 100 70, Vec2 70 70 ] } -- right
    ]


{-| Two squares with real space between them and no shared vertex or
edge -- genuinely disjoint, unreachable from one another.
-}
disjointSquares : List ParsedWalkbox
disjointSquares =
    [ { name = Nothing, polygon = [ Vec2 0 0, Vec2 10 0, Vec2 10 10, Vec2 0 10 ] }
    , { name = Nothing, polygon = [ Vec2 1000 1000, Vec2 1010 1000, Vec2 1010 1010, Vec2 1000 1010 ] }
    ]


{-| Two separate, non-overlapping walkboxes that share a full edge --
`top`'s own bottom edge (`(0,50)`-`(100,50)`) is also `bottom`'s own top
edge, mirroring a real, confirmed shape in `Diner.json` (`walkbox1`'s
`(3,127)-(466,127)` edge is also `walkbox4`'s own top edge, the whole
width of the room). A direct line crossing between them, away from
either box's own corner vertices, is a real regression case: naively
blocking on *any* walkbox edge crossing (rather than checking whether
what's just past the crossing is still walkable) would treat this shared
seam as a wall, forcing an unnecessary detour out to a distant shared
corner instead of a direct line straight across.
-}
adjoiningBoxes : List ParsedWalkbox
adjoiningBoxes =
    [ { name = Nothing, polygon = [ Vec2 0 0, Vec2 100 0, Vec2 100 50, Vec2 0 50 ] }
    , { name = Nothing, polygon = [ Vec2 0 50, Vec2 100 50, Vec2 100 100, Vec2 0 100 ] }
    ]


{-| Sum of consecutive leg lengths, `start` included as the implicit first
point -- used to prove a detoured path is genuinely longer than the direct
line it had to avoid, without pinning down exact waypoint coordinates.
-}
pathLength : Vec2 -> List Vec2 -> Float
pathLength start waypoints =
    List.foldl
        (\point ( total, previous ) -> ( total + Vector2.distance previous point, point ))
        ( 0, start )
        waypoints
        |> Tuple.first


suite : Test
suite =
    describe "Engine.Pathfinding.findPath"
        [ test "no walkboxes at all -- skips pathfinding, walks straight to the raw target" <|
            \_ ->
                Pathfinding.findPath [] (Vec2 0 0) (Vec2 500 500)
                    |> Expect.equal [ Vec2 500 500 ]
        , test "already at the target -- no legs to walk" <|
            \_ ->
                Pathfinding.findPath openRoom (Vec2 50 50) (Vec2 50 50)
                    |> Expect.equal []
        , test "an open room with nothing to route around returns a single, direct leg" <|
            \_ ->
                Pathfinding.findPath openRoom (Vec2 10 10) (Vec2 90 90)
                    |> Expect.equal [ Vec2 90 90 ]
        , test "a real obstacle forces a longer, detoured path than the blocked direct line" <|
            \_ ->
                let
                    start =
                        Vec2 10 10

                    end =
                        Vec2 90 90

                    path =
                        Pathfinding.findPath frameRoom start end

                    directDistance =
                        Vector2.distance start end
                in
                Expect.all
                    [ \_ -> path |> Expect.notEqual [ end ] -- proves it really detoured, not a direct line
                    , \_ -> pathLength start path |> Expect.greaterThan directDistance
                    , \_ -> List.reverse path |> List.head |> Expect.equal (Just end) -- still actually arrives
                    ]
                    ()
        , test "a target with real line-of-sight to the start still resolves directly even with other walkboxes around" <|
            \_ ->
                -- Both points sit in the same (bottom) strip -- no need to detour at all.
                Pathfinding.findPath frameRoom (Vec2 10 10) (Vec2 90 10)
                    |> Expect.equal [ Vec2 90 10 ]
        , test "genuinely disjoint walkboxes (no path exists) still resolve to a sensible fallback, not a crash or a no-op" <|
            \_ ->
                Pathfinding.findPath disjointSquares (Vec2 5 5) (Vec2 1005 1005)
                    |> Expect.equal [ Vec2 1005 1005 ]
        , test "a target far outside every walkbox is clamped onto the nearest edge, not left untouched" <|
            \_ ->
                Pathfinding.findPath openRoom (Vec2 50 50) (Vec2 500 50)
                    |> Expect.equal [ Vec2 100 50 ]
        , test "crossing between two separate walkboxes that share a full edge resolves directly, not via a distant shared corner" <|
            \_ ->
                Pathfinding.findPath adjoiningBoxes (Vec2 30 20) (Vec2 70 90)
                    |> Expect.equal [ Vec2 70 90 ]
        ]
