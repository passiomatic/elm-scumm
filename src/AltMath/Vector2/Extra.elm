module AltMath.Vector2.Extra exposing
    ( rotateCounterclockwise
    , toPoint
    , zero
    , toDirection
    )

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Canvas exposing (Point)
import Direction exposing (Direction(..))


-- import Round


zero =
    vec2 0 0


toPoint : Vec2 -> Point
toPoint v =
    ( v.x, v.y )


{-| Rotate vector 90 degrees counterclockwise.
-}
rotateCounterclockwise : Vec2 -> Vec2
rotateCounterclockwise value =
    vec2 -value.y value.x



-- toString : Vec2 -> String
-- toString value =
--     Round.round 2 value.x ++ ";" ++ Round.round 2 value.y



toDirection : Vec2 -> Direction
toDirection value =
    let
        vn = value
            |> Vector2.normalize

    in  
        if vn.x >= 0.4 then 
            East
        else if vn.x < -0.4 then 
            West 
        else if vn.y >= -0.6 then        
            North 
        else if vn.y < 0.6 then
            South
        else
            East
