module Engine.Rect exposing (Rect, codec, isPointInside, zero)

{-| An axis-aligned rectangle: `x`/`y` its top-left corner, in whatever
space its owner uses (an object's hotspot relative to its position, a
light's clipping rect, a frame's place in a sprite-sheet atlas).
-}

import AltMath.Vector2 exposing (Vec2)
import Codec exposing (Codec)


type alias Rect =
    { x : Float, y : Float, width : Float, height : Float }


{-| The empty rect at the origin: contains no point.
-}
zero : Rect
zero =
    Rect 0 0 0 0


{-| Strictly inside: a point on an edge isn't.
-}
isPointInside : Vec2 -> Rect -> Bool
isPointInside { x, y } rect =
    x < rect.x + rect.width && x > rect.x && y < rect.y + rect.height && y > rect.y


codec : Codec Rect
codec =
    Codec.object Rect
        |> Codec.field "x" .x Codec.float
        |> Codec.field "y" .y Codec.float
        |> Codec.field "width" .width Codec.float
        |> Codec.field "height" .height Codec.float
        |> Codec.buildObject
