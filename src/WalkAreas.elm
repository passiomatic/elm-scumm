module WalkAreas exposing (..)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Graph exposing (Graph) 
import Pathfinding exposing (WalkPath)

walkPathTestRoom: WalkPath
walkPathTestRoom = {
    outerLoop = 
        [
            (0, vec2 5 180),
            (1, vec2 314 180),
            (2, vec2 313 118),
            (3, vec2 5 117)
            ]
    , innerLoop = 
        [
            
        ]    
    }

walkTestRoom: Graph Vec2 ()
walkTestRoom =
    Graph.empty 
        |> Pathfinding.build walkPathTestRoom.outerLoop 
        |> Pathfinding.build walkPathTestRoom.innerLoop
    
walkPathBaseCorridor1: WalkPath
walkPathBaseCorridor1 = {
    outerLoop = 
        [
            (0, vec2 151 109),
            (1, vec2 187 109),
            (2, vec2 316 177),
            (3, vec2 307 187),
            (4, vec2 1 187),
            (5, vec2 1 165),
            (6, vec2 152 163)
            ]
    , innerLoop = 
        [
            
                (-1, vec2 182 144),
                (-2, vec2 203 170),
                (-3, vec2 218 143)
                
        ]    
    }

walkBaseCorridor1: Graph Vec2 ()
walkBaseCorridor1 =
    Graph.empty 
        |> Pathfinding.build walkPathBaseCorridor1.outerLoop 
        |> Pathfinding.build walkPathBaseCorridor1.innerLoop
    
