module Engine.Lighting exposing (falloff, tintAt)

{-| The color a lit actor is tinted with: the room's ambient, moved
toward each light it stands in. One color per actor, taken at its feet,
which the existing ambient-color shader multiplies every pixel by
(`Engine.Sprite`'s fragment shader).

This is DeloresDev's behavior as measured from its own dev build
(`design/Lighting.md`, "Measured against DeloresDev screenshots"), not
TWP's per-pixel `ambient + Σ lights`:

  - a light replaces the ambient rather than adding to it: in one light,
    `tint = mix(ambient, light.color, f)`;
  - `f` (`falloff`) is 1 inside `innerRadius`, falling linearly to 0 at
    `outerRadius`, by the distance from the light to the actor's feet;
  - a light with a clipping rect only counts when the feet are inside it
    (the rects are floor zones);
  - several lights add their pulls toward their own colors, clamped to
    `0..1` per channel -- **an assumption**: no screenshot has shown two
    lights on one actor yet.

Not here yet: per-light on/off state (every light is on), script-set
ambient, and the fire shimmer (`Light.flicker`: only `color` is used).
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Color exposing (Color)
import Engine.Geometry as Geometry
import Engine.Scene exposing (Light, Scene)


{-| The tint for an actor whose feet are at `feet` (room pixels) in
`scene`.
-}
tintAt : Scene -> Vec2 -> Color
tintAt scene feet =
    let
        ambient =
            Color.toRgba scene.ambientLight

        pull light =
            let
                f =
                    if inClip feet light then
                        falloff (Vector2.distance feet light.position) light

                    else
                        0

                color =
                    Color.toRgba light.color
            in
            { red = f * (color.red - ambient.red)
            , green = f * (color.green - ambient.green)
            , blue = f * (color.blue - ambient.blue)
            }

        pulls =
            List.map pull scene.lights

        channel ambientValue part =
            clamp 0 1 (ambientValue + List.sum (List.map part pulls))
    in
    Color.rgb
        (channel ambient.red .red)
        (channel ambient.green .green)
        (channel ambient.blue .blue)


{-| How strongly `light` reaches a point `distance` room pixels from its
center: 1 up to `innerRadius`, then linearly down to 0 at `outerRadius`.
-}
falloff : Float -> Light -> Float
falloff distance light =
    if distance <= light.innerRadius then
        1

    else if light.outerRadius <= light.innerRadius then
        0

    else
        clamp 0 1 ((light.outerRadius - distance) / (light.outerRadius - light.innerRadius))


{-| Whether `feet` is inside `light`'s clipping rect (relative to its
position, like an object's hotspot); always true for a light without one.
-}
inClip : Vec2 -> Light -> Bool
inClip feet light =
    case light.clipping of
        Just rect ->
            Geometry.isPointInside (Vector2.sub feet light.position) rect

        Nothing ->
            True
