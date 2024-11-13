module AltMath.Vector2.Extra exposing
    ( toDirection
    , toPoint
    , toString
    , zero
    , codec
    )

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Canvas exposing (Point)
import Codec exposing (Codec, Error, Value)
import Direction exposing (Direction(..))
import Round


zero =
    vec2 0 0


toPoint : Vec2 -> Point
toPoint v =
    ( v.x, v.y )



-- {-| Rotate vector 90 degrees counterclockwise.
-- -}
-- rotateCounterclockwise : Vec2 -> Vec2
-- rotateCounterclockwise value =
--     vec2 -value.y value.x


toString : Vec2 -> String
toString value =
    Round.round 1 value.x ++ ";" ++ Round.round 2 value.y


toDirection : Vec2 -> Direction
toDirection v =
    if v.x >= 0.5 then
        East

    else if v.x <= -0.5 then
        West

    else if v.x < 0.5 && v.x > -0.5 && v.y < 0 then
        North

    else
        South


codec : Codec Vec2
codec =
    Codec.object Vec2
        |> Codec.field "x" .x Codec.float
        |> Codec.field "y" .y Codec.float
        |> Codec.buildObject