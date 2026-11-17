module Test.Engine.Pathfinding exposing (suite)

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Engine.Pathfinding as Pathfinding
import Engine.Walkbox as Walkbox exposing (Walkbox)
import Expect
import Graph
import Test exposing (Test, describe, test)


{-| A single, open 100x100 floor -- nothing to route around, so any two
points inside it should always have a direct line of sight.
-}
openScene : List Walkbox
openScene =
    [ { name = Nothing
      , polygon = [ Vec2 0 0, Vec2 100 0, Vec2 100 100, Vec2 0 100 ]
      }
    ]


{-| Four strips tiling a "picture frame" around a real, unwalkable hole at
`(30,30)`-`(70,70)` -- the direct straight line between a point in the
bottom strip and a point in the top strip cuts right through that hole, so
a real path has to detour around it via the left or right strip.
-}
frameScene : List Walkbox
frameScene =
    [ { name = Nothing, polygon = [ Vec2 0 0, Vec2 100 0, Vec2 100 30, Vec2 0 30 ] } -- bottom
    , { name = Nothing, polygon = [ Vec2 0 70, Vec2 100 70, Vec2 100 100, Vec2 0 100 ] } -- top
    , { name = Nothing, polygon = [ Vec2 0 30, Vec2 30 30, Vec2 30 70, Vec2 0 70 ] } -- left
    , { name = Nothing, polygon = [ Vec2 70 30, Vec2 100 30, Vec2 100 70, Vec2 70 70 ] } -- right
    ]


{-| Two squares with real space between them and no shared vertex or
edge -- genuinely disjoint, unreachable from one another.
-}
disjointSquares : List Walkbox
disjointSquares =
    [ { name = Nothing, polygon = [ Vec2 0 0, Vec2 10 0, Vec2 10 10, Vec2 0 10 ] }
    , { name = Nothing, polygon = [ Vec2 1000 1000, Vec2 1010 1000, Vec2 1010 1010, Vec2 1000 1010 ] }
    ]


{-| Two separate, non-overlapping walkboxes that share a full edge --
`top`'s own bottom edge (`(0,50)`-`(100,50)`) is also `bottom`'s own top
edge, mirroring a real, confirmed shape in `Diner.json` (`walkbox1`'s
`(3,127)-(466,127)` edge is also `walkbox4`'s own top edge, the whole
width of the scene). A direct line crossing between them, away from
either box's own corner vertices, is a real regression case: naively
blocking on _any_ walkbox edge crossing (rather than checking whether
both sides of the crossing are walkable) would treat this shared
seam as a wall, forcing an unnecessary detour out to a distant shared
corner instead of a direct line straight across.
-}
adjoiningBoxes : List Walkbox
adjoiningBoxes =
    [ { name = Nothing, polygon = [ Vec2 0 0, Vec2 100 0, Vec2 100 50, Vec2 0 50 ] }
    , { name = Nothing, polygon = [ Vec2 0 50, Vec2 100 50, Vec2 100 100, Vec2 0 100 ] }
    ]


{-| The Diner's four real walkboxes, as in `delores/Scenes/Diner.json`: the
main floor (`dinerFloor` and `dinerFront`, which share their whole-width
`y = 127` edge), and two walkboxes that touch neither: behind the counter
(`dinerCounter`, Sandy's) and the kitchen (`dinerKitchen`, Dave's).
-}
dinerFloor : Walkbox
dinerFloor =
    walkbox [ ( 466, 127 ), ( 3, 127 ), ( 3, 96 ), ( 32, 96 ), ( 34, 101 ), ( 51, 101 ), ( 59, 97 ), ( 150, 97 ), ( 153, 103 ), ( 133, 103 ), ( 146, 123 ), ( 190, 123 ), ( 195, 120 ), ( 209, 120 ), ( 217, 123 ), ( 244, 123 ), ( 247, 120 ), ( 262, 120 ), ( 268, 123 ), ( 293, 123 ), ( 296, 120 ), ( 313, 120 ), ( 324, 123 ), ( 342, 123 ), ( 348, 120 ), ( 361, 120 ), ( 369, 124 ), ( 395, 124 ), ( 401, 120 ), ( 417, 120 ), ( 422, 124 ), ( 456, 124 ) ]


dinerCounter : Walkbox
dinerCounter =
    walkbox [ ( 167, 99 ), ( 174, 99 ), ( 187, 107 ), ( 372, 107 ), ( 388, 113 ), ( 184, 113 ) ]


dinerKitchen : Walkbox
dinerKitchen =
    walkbox [ ( 211, 96 ), ( 356, 96 ), ( 358, 104 ), ( 207, 104 ) ]


dinerFront : Walkbox
dinerFront =
    walkbox [ ( 3, 127 ), ( 466, 127 ), ( 469, 166 ), ( 15, 166 ) ]


diner : List Walkbox
diner =
    [ dinerFloor, dinerCounter, dinerKitchen, dinerFront ]


{-| A floor with a narrow nook rising from its top edge to a tip at
`(15,40)`. A line from the tip to the floor's corner at `(100,100)`
leaves the nook at once and comes back onto the floor across the top
edge, at about `(29,50)`, cutting the corner between them: the shape of
MainStreet's nook at `(1981,124)`. Two corners, so the graph built for
the scene decides whether they see each other.
-}
nook : List Walkbox
nook =
    [ walkbox [ ( 0, 100 ), ( 0, 50 ), ( 10, 50 ), ( 15, 40 ), ( 20, 50 ), ( 100, 50 ), ( 100, 100 ) ] ]


{-| Two of Nickel's real walkboxes, as in `delores/Scenes/Nickel.json`
(Natalie's desk and its path, which don't connect to these, are left
out). `nickelStacks` is a set of strips around the paper stacks' bases,
from the door at the back to the band behind the near stack; it meets
`nickelFloor`, the front floor, only on the right, past the stacks.
-}
nickelStacks : Walkbox
nickelStacks =
    walkbox [ ( 246, 102 ), ( 290, 102 ), ( 291, 104 ), ( 335, 104 ), ( 337, 105 ), ( 282, 105 ), ( 281, 109 ), ( 340, 109 ), ( 341, 110 ), ( 278, 110 ), ( 277, 107 ), ( 192, 107 ), ( 184, 114 ), ( 317, 114 ), ( 323, 123 ), ( 336, 124 ), ( 351, 138 ), ( 303, 147 ), ( 301, 125 ), ( 300, 120 ), ( 162, 120 ), ( 188, 105 ), ( 244, 105 ) ]


nickelFloor : Walkbox
nickelFloor =
    walkbox [ ( 3, 147 ), ( 0, 121 ), ( 104, 121 ), ( 124, 110 ), ( 123, 105 ), ( 144, 104 ), ( 118, 125 ), ( 301, 125 ), ( 303, 147 ) ]


walkbox : List ( Float, Float ) -> Walkbox
walkbox points =
    { name = Nothing, polygon = List.map (\( x, y ) -> Vec2 x y) points }


{-| Where a path ends: its last leg, or `start` if there's nothing to walk.
-}
arrival : Vec2 -> List Vec2 -> Vec2
arrival start path =
    List.reverse path |> List.head |> Maybe.withDefault start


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
    describe "Engine.Pathfinding"
        [ findPathSuite
        , closestReachableSuite
        , regionsSuite
        ]


closestReachableSuite : Test
closestReachableSuite =
    describe "Engine.Pathfinding.closestReachable"
        [ test "a point in the start's region is itself" <|
            \_ ->
                Pathfinding.closestReachable (Pathfinding.regions openScene) (Vec2 10 10) (Vec2 90 40)
                    |> Expect.equal (Vec2 90 40)
        , test "a point outside every walkbox lands on the nearest edge" <|
            \_ ->
                Pathfinding.closestReachable (Pathfinding.regions openScene) (Vec2 50 50) (Vec2 500 50)
                    |> Expect.equal (Vec2 100 50)
        , test "a point in a region that doesn't connect lands in the start's own" <|
            \_ ->
                Pathfinding.closestReachable (Pathfinding.regions disjointSquares) (Vec2 5 5) (Vec2 1005 1005)
                    |> Expect.equal (Vec2 10 10)
        , test "no regions: the point itself" <|
            \_ ->
                Pathfinding.closestReachable [] (Vec2 5 5) (Vec2 1005 1005)
                    |> Expect.equal (Vec2 1005 1005)
        ]


regionsSuite : Test
regionsSuite =
    describe "Engine.Pathfinding.regions"
        [ test "the Diner's walkboxes make three regions, in the scene's order: the main floor, the counter, the kitchen" <|
            \_ ->
                Pathfinding.regions diner
                    |> List.map .walkboxes
                    |> Expect.equal [ [ dinerFloor, dinerFront ], [ dinerCounter ], [ dinerKitchen ] ]
        , test "walkboxes that only touch through others are still one region" <|
            \_ ->
                Pathfinding.regions frameScene
                    |> List.map .walkboxes
                    |> Expect.equal [ frameScene ]
        , test "each region's graph has a node per distinct point of its walkboxes" <|
            \_ ->
                -- 16 corners, 4 of them shared by two strips.
                Pathfinding.regions frameScene
                    |> List.map (.graph >> Graph.size)
                    |> Expect.equal [ 12 ]
        , test "no walkboxes, no regions" <|
            \_ ->
                Pathfinding.regions []
                    |> Expect.equal []
        ]


findPathSuite : Test
findPathSuite =
    describe "Engine.Pathfinding.findPath"
        [ test "no walkboxes at all -- skips pathfinding, walks straight to the raw target" <|
            \_ ->
                Pathfinding.findPath [] (Vec2 0 0) (Vec2 500 500)
                    |> Expect.equal [ Vec2 500 500 ]
        , test "already at the target -- no legs to walk" <|
            \_ ->
                Pathfinding.findPath (Pathfinding.regions openScene) (Vec2 50 50) (Vec2 50 50)
                    |> Expect.equal []
        , test "an open scene with nothing to route around returns a single, direct leg" <|
            \_ ->
                Pathfinding.findPath (Pathfinding.regions openScene) (Vec2 10 10) (Vec2 90 90)
                    |> Expect.equal [ Vec2 90 90 ]
        , test "a real obstacle forces a longer, detoured path than the blocked direct line" <|
            \_ ->
                let
                    start =
                        Vec2 10 10

                    end =
                        Vec2 90 90

                    path =
                        Pathfinding.findPath (Pathfinding.regions frameScene) start end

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
                Pathfinding.findPath (Pathfinding.regions frameScene) (Vec2 10 10) (Vec2 90 10)
                    |> Expect.equal [ Vec2 90 10 ]
        , test "a target in a walkbox that doesn't connect to the start's lands on the start's own region, never a straight line across" <|
            \_ ->
                Pathfinding.findPath (Pathfinding.regions disjointSquares) (Vec2 5 5) (Vec2 1005 1005)
                    |> Expect.equal [ Vec2 10 10 ]
        , test "a start outside every walkbox uses the nearest walkbox's region" <|
            \_ ->
                Pathfinding.findPath (Pathfinding.regions disjointSquares) (Vec2 -5 5) (Vec2 1005 1005)
                    |> arrival (Vec2 -5 5)
                    |> Expect.equal (Vec2 10 10)
        , test "a target far outside every walkbox is clamped onto the nearest edge, not left untouched" <|
            \_ ->
                Pathfinding.findPath (Pathfinding.regions openScene) (Vec2 50 50) (Vec2 500 50)
                    |> Expect.equal [ Vec2 100 50 ]
        , test "crossing between two separate walkboxes that share a full edge resolves directly, not via a distant shared corner" <|
            \_ ->
                Pathfinding.findPath (Pathfinding.regions adjoiningBoxes) (Vec2 30 20) (Vec2 70 90)
                    |> Expect.equal [ Vec2 70 90 ]
        , test "a line that leaves the floor at a corner and comes back across an edge is blocked" <|
            \_ ->
                Pathfinding.findPath (Pathfinding.regions nook) (Vec2 15 40) (Vec2 100 100)
                    |> Expect.equal [ Vec2 20 50, Vec2 100 100 ]
        , test "from Nickel's door, a walk to the front floor goes round behind the paper stacks, not under the middle one" <|
            \_ ->
                Pathfinding.findPath (Pathfinding.regions [ nickelStacks, nickelFloor ]) (Vec2 266 103) (Vec2 200 130)
                    |> Expect.equal [ Vec2 244 105, Vec2 192 107, Vec2 184 114, Vec2 300 120, Vec2 301 125, Vec2 200 130 ]
        , describe "the Diner's real walkboxes: an actor never walks into a region she didn't start in"
            [ test "from the main floor, a target behind the counter stops at the counter's front" <|
                \_ ->
                    Pathfinding.findPath (Pathfinding.regions diner) (Vec2 100 140) (Vec2 280 110)
                        |> arrival (Vec2 100 140)
                        |> Expect.equal (Vec2 280 123)
            , test "from the main floor, a target in the kitchen stops on the main floor" <|
                \_ ->
                    let
                        end =
                            Pathfinding.findPath (Pathfinding.regions diner) (Vec2 300 125) (Vec2 280 100)
                                |> arrival (Vec2 300 125)
                    in
                    Expect.all
                        [ \_ -> Walkbox.contains end dinerKitchen |> Expect.equal False
                        , \_ -> Walkbox.clampToWalkable end [ dinerFloor, dinerFront ] |> Expect.equal end
                        ]
                        ()
            , test "from behind the counter, a target on the main floor stays behind the counter" <|
                \_ ->
                    Pathfinding.findPath (Pathfinding.regions diner) (Vec2 280 110) (Vec2 100 140)
                        |> arrival (Vec2 280 110)
                        |> Expect.equal (Walkbox.clampToWalkable (Vec2 100 140) [ dinerCounter ])
            , test "from the kitchen, a target on the main floor stays in the kitchen" <|
                \_ ->
                    Pathfinding.findPath (Pathfinding.regions diner) (Vec2 280 100) (Vec2 100 140)
                        |> arrival (Vec2 280 100)
                        |> Expect.equal (Walkbox.clampToWalkable (Vec2 100 140) [ dinerKitchen ])
            , test "a target just off the floor's edge (Sandy's talk spot, by the counter) is snapped onto the edge and still reached" <|
                \_ ->
                    Pathfinding.findPath (Pathfinding.regions diner) (Vec2 104 98) (Vec2 136 106)
                        |> arrival (Vec2 104 98)
                        |> Expect.equal (Walkbox.clampToWalkable (Vec2 136 106) [ dinerFloor ])
            , test "a walk across the seam between the two main-floor walkboxes still goes straight there" <|
                \_ ->
                    Pathfinding.findPath (Pathfinding.regions diner) (Vec2 100 110) (Vec2 100 150)
                        |> Expect.equal [ Vec2 100 150 ]
            ]
        ]
