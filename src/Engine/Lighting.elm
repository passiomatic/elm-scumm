module Engine.Lighting exposing
    ( Light
    , Lighting
    , default
    , enableLight
    , falloff
    , lightCodec
    , tintAt
    )

{-| A scene's lighting (`Lighting`): its ambient color and its authored
lights (`Light`), which together tint the lit sprites drawn in it
(`tintAt`; an actor's `useLighting`). Its tile layers are never lit:
their art is already painted with the scene's light (`design/Lighting.md`).
Read from the scene's file (`Engine.Scene`'s codec, through `lightCodec`);
a scene's `lighting` field.

`tintAt` is the color a lit actor is tinted with: the scene's ambient,
moved toward each light it stands in. One color per actor, taken at its
feet, which the sprite's fragment shader multiplies every pixel by.
This is DeloresDev's behavior as measured from its own dev build
(`design/Lighting.md`, "Measured against DeloresDev screenshots"), not
TWP's per-pixel `ambient + Σ lights`:

  - a light replaces the ambient rather than adding to it: in one light,
    `tint = mix(ambient, light.color, f)`;
  - `f` (`falloff`) is 1 inside `innerRadius`, falling linearly to 0 at
    `outerRadius`, by the distance from the light to the actor's feet;
  - a light with a clipping rect only counts when the feet are inside it
    (the rects are floor zones);
  - several lights mix one after another, in `id` order: each moves the
    tint so far toward its own color by its own `f`. Measured from a
    recording of the Alleyway's neon, whose lights 0 and 1 overlap
    (`design/Lighting.md`, "Overlapping lights").

A fire's light flickers (`Light.flicker`, `colorAt`).

A light that's off (`Light.on`, switched by scripts through `enableLight`)
doesn't count at all. A script can also change the ambient
(`Engine.Scene.setAmbientLight`).

-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Codec exposing (Codec)
import Color exposing (Color)
import Color.Extra
import Engine.Rect as Rect exposing (Rect)
import Random
import Time exposing (Posix)


{-| The scene's ambient color, and its lights.
-}
type alias Lighting =
    { ambient : Color
    , lights : List Light
    }


{-| White ambient and no lights: what's drawn looks exactly as authored.
-}
default : Lighting
default =
    { ambient = Color.white
    , lights = []
    }


{-| One authored scene light. Field meanings come from surveying all 61 lights across every real DeloresDev
scene (`.wimpy`), cross-checked against the scenes' own `.dinky` scripts --
not from `engines/twp`, whose lights are created by script with a
different, cone-based field set (`createLight`/`lightConeAngle`/...) and
never read from the scene file at all:

  - `id`: contiguous `0..n-1` per scene -- the handle DeloresDev's own
    `roomLightEnable(id, YES/NO)` addresses.

  - `position`: the light's center, top-down scene pixels (flipped from
    `.wimpy`'s floor-up at conversion time, `scripts/convert_wimpy.py`).
    Floor-up is **inferred**, not documented: MainStreet's three evenly
    spaced street-lamp lights only land on the sidewalk read that way.

  - `color`: rgb only -- the source alpha is always 0 (61/61), unused.

  - `innerRadius`/`outerRadius`: radial falloff, inner always `<` outer;
    `innerRadius` can be `0` (3 real lights). The exact curve between the
    two is unknown.

  - `flicker`: `color2`/`rate` in the source, present only on the two
    trashcan-fire lights (AStreet 0, Bank 4) -- a data-driven flicker
    (`colorAt`). Neon-style flicker is something else entirely: script
    loops toggling `roomLightEnable`.

  - `clipping`: a rect relative to `position`, same top-down-additive
    shape as `ObjectEntry.hotspot` (every real one contains the origin);
    `Nothing` where the source has its `((0,0),(0,0))` "no clipping"
    sentinel.

  - `on`: whether the light is on (`enableLight`). Not in the scene's
    file: it's runtime state, and every light starts on (scripts only
    ever switch 6 of the 61; the other 55 would never show otherwise).

-}
type alias Light =
    { id : Int
    , position : Vec2
    , color : Color
    , innerRadius : Float
    , outerRadius : Float
    , flicker : Maybe Flicker
    , clipping : Maybe Rect
    , on : Bool
    }


{-| A light's flicker: the second color its color is picked against, and
the seconds between picks (`colorAt`; both real flickering lights use
`0.0105`).
-}
type alias Flicker =
    { color : Color
    , rate : Float
    }


{-| `flicker`/`clipping` are genuinely absent (not `null`) on lights that
don't have them -- `Codec.optionalField`, same reasoning as
`objectEntryCodec`'s own doc. `on` isn't in the file: every light decodes
on, and switching one never changes what's saved.
-}
lightCodec : Codec Light
lightCodec =
    Codec.object
        (\id position color innerRadius outerRadius flicker clipping ->
            Light id position color innerRadius outerRadius flicker clipping True
        )
        |> Codec.field "id" .id Codec.int
        |> Codec.field "position" .position Vector2.codec
        |> Codec.field "color" .color Color.Extra.codec
        |> Codec.field "innerRadius" .innerRadius Codec.float
        |> Codec.field "outerRadius" .outerRadius Codec.float
        |> Codec.optionalField "flicker" .flicker flickerCodec
        |> Codec.optionalField "clipping" .clipping Rect.codec
        |> Codec.buildObject


flickerCodec : Codec Flicker
flickerCodec =
    Codec.object Flicker
        |> Codec.field "color" .color Color.Extra.codec
        |> Codec.field "rate" .rate Codec.float
        |> Codec.buildObject


{-| The tint at `time` for an actor whose feet are at `feet` (scene
pixels), lit by `lighting`: the ambient, mixed toward each light that's
on, in `id` order.
-}
tintAt : Posix -> Lighting -> Vec2 -> Color
tintAt time lighting feet =
    let
        mixToward light tint =
            let
                f =
                    if inClip feet light then
                        falloff (Vector2.distance feet light.position) light

                    else
                        0

                color =
                    Color.toRgba (colorAt time light)

                between from to =
                    from + (to - from) * f
            in
            { red = between tint.red color.red
            , green = between tint.green color.green
            , blue = between tint.blue color.blue
            }

        ambient =
            Color.toRgba lighting.ambient

        tinted =
            lighting.lights
                |> List.filter .on
                |> List.sortBy .id
                |> List.foldl mixToward { red = ambient.red, green = ambient.green, blue = ambient.blue }
    in
    Color.rgb tinted.red tinted.green tinted.blue


{-| Turns the light `id` on or off: DeloresDev's `roomLightEnable(id,
state)`. An `id` the scene has no light for changes nothing; every call in
DeloresDev's scripts names a real one.
-}
enableLight : Int -> Bool -> Lighting -> Lighting
enableLight id on lighting =
    { lighting
        | lights =
            List.map
                (\light ->
                    if light.id == id then
                        { light | on = on }

                    else
                        light
                )
                lighting.lights
    }


{-| `light`'s color at `time`. A flickering light (`flicker`) picks a new
color every `rate` seconds: each channel a random value between its
`color`'s and its `flicker.color`'s, picked on its own.

That's what a recording of DeloresDev's AStreet fire shows
(`design/Lighting.md`, "The fire's flicker"): the lit characters' colors
change on almost every frame, the green and blue channels hardly move
together, each spreads evenly between the two colors' values, and
nothing goes beyond them. `rate` is 0.0105 s on both fires, under a
frame, so a new pick every frame. Reading `rate` as the time between
picks is an inference: one value can't confirm it.

The picks are seeded from the light's `id` and the `rate`-long slot
`time` falls in, so the color is a function of the time alone, like an
animation's frame: no stored state.

-}
colorAt : Posix -> Light -> Color
colorAt time light =
    case light.flicker of
        Just flicker ->
            if flicker.rate > 0 then
                let
                    slot =
                        floor (toFloat (Time.posixToMillis time) / (flicker.rate * 1000))

                    ( picks, _ ) =
                        Random.step
                            (Random.map3 (\r g b -> { red = r, green = g, blue = b })
                                (Random.float 0 1)
                                (Random.float 0 1)
                                (Random.float 0 1)
                            )
                            (Random.initialSeed (slot * 128 + light.id))

                    from =
                        Color.toRgba light.color

                    to =
                        Color.toRgba flicker.color

                    between a b t =
                        a + (b - a) * t
                in
                Color.rgb
                    (between from.red to.red picks.red)
                    (between from.green to.green picks.green)
                    (between from.blue to.blue picks.blue)

            else
                light.color

        Nothing ->
            light.color


{-| How strongly `light` reaches a point `distance` scene pixels from its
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
            Rect.isPointInside (Vector2.sub feet light.position) rect

        Nothing ->
            True
