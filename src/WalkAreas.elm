module WalkAreas exposing (..)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Graph exposing (Graph) 

walkTestRoomOuter = [
    (0, vec2 5 180),
    (1, vec2 314 180),
    (2, vec2 313 118),
    (3, vec2 5 117)
    ]


--walkTestRoom =
--    Polygon2d.withHoles [] walkTestRoomOuter  
--  Graph.empty 
--  |> Pathfinding.updateGraph walkBaseCorridor1Outer 
--  |> Pathfinding.updateGraph walkBaseCorridor1Inner     
walkBaseCorridor1Outer = [
    (0, vec2 151 109),
    (1, vec2 187 109),
    (2, vec2 316 177),
    (3, vec2 307 187),
    (4, vec2 1 187),
    (5, vec2 1 165),
    (6, vec2 152 163)
    ]

walkBaseCorridor1Inner = [
        (-1, vec2 182 144),
        (-2, vec2 203 170),
        (-3, vec2 218 143)
        ]


--walkBaseCorridor1 =
--    Polygon2d.withHoles [] walkBaseCorridor1Outer  
--  Graph.empty 
--  |> Pathfinding.updateGraph walkBaseCorridor1Outer 
--  |> Pathfinding.updateGraph walkBaseCorridor1Inner     
