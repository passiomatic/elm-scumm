module AltMath.Vector2.Extra exposing
    ( codec
    , fromDirection
    , perpDot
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


{-| The "Perp. Dot" product, as defined in the Graphics Gem IV book.
See <https://stackoverflow.com/a/243977>

Find the scalar 'cross product' of two vectors in 2D. This is useful in many of the same ways as the 3D cross product:

- Its length is equal to the product of the lengths of the two given vectors and the sine of the angle between them, so it can be used as a metric to determine if two vectors are nearly parallel.
- The sign of the result indicates the direction of rotation from the first vector to the second (positive indicates a counterclockwise rotation and negative indicates a clockwise rotation), similar to how the direction of the 3D cross product indicates the direction of rotation.

-}
perpDot : Vec2 -> Vec2 -> Float
perpDot v1 v2 =
    (v1.x * v2.y) - (v1.y * v2.x)


codec : Codec Vec2
codec =
    Codec.object Vec2
        |> Codec.field "x" .x Codec.float
        |> Codec.field "y" .y Codec.float
        |> Codec.buildObject
