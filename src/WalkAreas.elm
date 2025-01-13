module WalkAreas exposing (..)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Graph exposing (Graph) 
import Pathfinding exposing (WalkPath)

walkPathTestRoom: WalkPath
walkPathTestRoom = {
    outerLoop = 
        [   
            (0, vec2 231 118),
            (1, vec2 268 136),
            (2, vec2 314 117),
            (3, vec2 316 187),
            (4, vec2 5 187),
            (5, vec2 5 119)
            ]
    , innerLoop = 
        [
            
                (-1, vec2 212 146),
                (-2, vec2 234 122),
                (-3, vec2 294 122),
                (-4, vec2 308 146),
                (-5, vec2 301 184),
                (-6, vec2 224 186)
                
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
            (0, vec2 190 108),
            (1, vec2 317 180),
            (2, vec2 315 188),
            (3, vec2 3 187),
            (4, vec2 3 164),
            (5, vec2 151 164),
            (6, vec2 150 108)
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
        |> Pathfinding.build walkPathBaseCorridor1.innerLoop
    
