module AltMath.Vector2.Extra exposing
    ( codec
    , fromDirection
    , fromTuple
    , round_
    , toDirection
    , toString
    , zero
    )

import AltMath.Vector2 exposing (Vec2, vec2)
import Codec exposing (Codec)
import Engine.Direction exposing (Direction(..))
import Round


zero : Vec2
zero =
    vec2 0 0


fromTuple : ( Float, Float ) -> Vec2
fromTuple ( x, y ) =
    vec2 x y


toString : Vec2 -> String
toString value =
    Round.round 1 value.x ++ ";" ++ Round.round 2 value.y


toDirection : Vec2 -> Direction
toDirection v =
    if v.x >= 0.5 then
        Right

    else if v.x <= -0.5 then
        Left

    else if v.x < 0.5 && v.x > -0.5 && v.y < 0 then
        Back

    else
        Front


{-| The inverse of `toDirection`: a canonical unit vector for each direction,
matching `toDirection`'s own sign convention (`+x = Right`, `-x = Left`,
`-y = Back`, `+y = Front`).
-}
fromDirection : Direction -> Vec2
fromDirection direction =
    case direction of
        Right ->
            vec2 1 0

        Left ->
            vec2 -1 0

        Back ->
            vec2 0 -1

        Front ->
            vec2 0 1


round_ : Vec2 -> Vec2
round_ v =
    vec2 (toFloat (round v.x)) (toFloat (round v.y))


codec : Codec Vec2
codec =
    Codec.object Vec2
        |> Codec.field "x" .x Codec.float
        |> Codec.field "y" .y Codec.float
        |> Codec.buildObject
