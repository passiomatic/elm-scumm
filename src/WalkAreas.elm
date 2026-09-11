module WalkAreas exposing (..)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Graph exposing (Graph) 
import Pathfinding exposing (WalkPath)

walkPathBaseCorridor1: WalkPath
walkPathBaseCorridor1 = {
    outerLoop = 
        [   
            (0, vec2 150 108),
            (1, vec2 151 164),
            (2, vec2 3 164),
            (3, vec2 3 187),
            (4, vec2 315 188),
            (5, vec2 317 180),
            (6, vec2 190 108)
            ]
    , innerLoop = 
        [
            
                (-1, vec2 177 139),
                (-2, vec2 212 140),
                (-3, vec2 227 160),
                (-4, vec2 183 164)
                
        ]    
    }

walkBaseCorridor1: Graph Vec2 ()
walkBaseCorridor1 =
    Graph.empty 
        |> Pathfinding.build walkPathBaseCorridor1.outerLoop 
        |> Pathfinding.buildInner walkPathBaseCorridor1.innerLoop
    
