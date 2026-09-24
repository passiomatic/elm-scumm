module Engine.SceneFx exposing (SceneFx, blindsDown, blindsUp, entitiesWithZOrder, fadeIn, fadeOut, fromName, none, update)

{-| Whole-*scene* screen effects ("blinds" wipe, black-overlay fade),
rendered as real WebGL `Entity` values -- `entitiesWithZOrder` slots
straight into the same combined, sorted entity list `Main.elm`'s
`sceneView` already builds from `Engine.Scene.entitiesWithZOrder`/
`Engine.Actor.toEntity`. Named `SceneFx`, not the bare `Fx` this module
used to be (a top-level, non-`Engine`-namespaced module) -- moved under
`Engine.*` now that it's driven directly by an `Engine.Scene` native
(`Scene.transition`), matching every other engine-internal module's own
home (`Engine.Actor`, `Engine.Scene`, `Engine.Load`, ...); "SceneFx"
itself reads unambiguously as "an effect over an entire rendered scene"
rather than some more general effects concept.

Script-triggered only, via `Scene.transition(name, time)` (`Engine.Scene`'s
own natives) -- nothing here fires automatically any more (see
`Main.elm`'s `ChangeRoom` handler, which used to append `StartFx
blindsUp` to every room change unconditionally; real DeloresDev/`engines/
twp` both confirm ordinary room travel has no automatic transition at
all, it's the calling script's own choice, paired with an explicit
`Thread.wait_for` to wait out the effect's own duration).

Deliberately its own small shader pair, not a reuse of
`Engine.Shaders`' textured one: an effect here is a flat color, no
atlas/UV needed, and -- the actual point -- `Uniforms` here carries no
`cameraOffset`/`parallax` at all, unlike `Engine.Shaders.Uniforms`. That
absence is what makes this screen-fixed (matching `Hud.render`'s own
screen-fixed Canvas transform) rather than scrolling with the room the
way `Engine.Scene`'s own entities correctly do.
-}

import Color exposing (Color)
import Engine.Geometry as Geometry
import Math.Matrix4 exposing (Mat4)
import Math.Vector2 as V2
import Math.Vector4 as V4
import WebGL exposing (Entity, Mesh, Shader)
import WebGL.Settings.Blend as Blend


backgroundColor : Color
backgroundColor =
    Color.rgb (26 / 255) (39 / 255) (59 / 255)


blindCount =
    8


{-| `direction`/`duration`/`timeout` shared by every timed variant below
-- `direction` picks which end of the animation a variant lerps from/to
(sign convention: positive = covering the screen, negative = revealing
it, matching `blindsDown`/`blindsUp`'s own existing sign). `duration` is
the caller-supplied total length (`Scene.transition`'s own `time`
argument, no longer a fixed constant) -- kept alongside the
ticking-down `timeout` so the animation's own progress fraction
(`(duration - timeout) / duration`) stays computable at any point,
which a bare remaining-`timeout` alone can't give you once duration
isn't a shared constant every caller already knows. Not exposed -- an
internal representation detail, same as `Blinds`/`Overlay`/`None`
themselves; every caller only ever touches `SceneFx` through the smart
constructors below.
-}
type alias Timing =
    { direction : Int
    , duration : Float
    , timeout : Float
    }


type SceneFx
    = Blinds Timing
    | Overlay Timing
    | None


blindsUp : Float -> SceneFx
blindsUp duration =
    Blinds (Timing -1 duration duration)


blindsDown : Float -> SceneFx
blindsDown duration =
    Blinds (Timing 1 duration duration)


{-| A black-overlay translucency ramp, alpha 1 -> 0 (screen starts
covered, becomes visible) -- **not** a cross-fade between two rendered
frames (real `engines/twp`'s own `roomFade` does that; this engine has
no texture-ping-pong render pipeline to support it, and real DeloresDev
itself doesn't do that either -- its own `overlayColorTo`/`overlayColor`
is this exact same flat-color alpha ramp). Hardcoded to `backgroundColor`
for now, same as blinds -- `Scene.transition` doesn't expose an
arbitrary color yet; a future `Scene.overlay_color(startColor, endColor,
time)` could reuse `Overlay`/`overlayMesh` directly with a real color
parameter instead.
-}
fadeIn : Float -> SceneFx
fadeIn duration =
    Overlay (Timing -1 duration duration)


{-| The reverse of `fadeIn` -- alpha 0 -> 1, screen starts visible,
becomes fully covered.
-}
fadeOut : Float -> SceneFx
fadeOut duration =
    Overlay (Timing 1 duration duration)


none : SceneFx
none =
    None


{-| `"blinds_up"`/`"blinds_down"`/`"fade_in"`/`"fade_out"` -> the matching
smart constructor, `time` threaded straight through as the new effect's
own `duration`. `Nothing` for anything else -- the single place effect-
name knowledge lives; both `Engine.Scene`'s `transition` native (to
validate `name` before queuing anything) and `Engine.Load.toWorldChange`
(to actually build the `WorldChange`) call this same function, so the
two can never disagree about which names are real.
-}
fromName : String -> Float -> Maybe SceneFx
fromName name time =
    case name of
        "blinds_up" ->
            Just (blindsUp time)

        "blinds_down" ->
            Just (blindsDown time)

        "fade_in" ->
            Just (fadeIn time)

        "fade_out" ->
            Just (fadeOut time)

        _ ->
            Nothing


{-| `Nothing` once `timing.timeout` runs out -- the caller (`update`,
below) falls back to `None` at that point. No `runLock`/locking here any
more -- `Scene.transition` is fire-and-continue like every other native
(see this module's own top doc); a script waits out this duration
itself, explicitly, via `Thread.wait_for`, the same real idiom both
reference engines use.
-}
tickTiming : Float -> Timing -> Maybe Timing
tickTiming dt timing =
    if timing.timeout > 0 then
        Just { timing | timeout = timing.timeout - dt }

    else
        Nothing


update : Float -> { a | fx : SceneFx } -> { a | fx : SceneFx }
update dt model =
    case model.fx of
        Blinds timing ->
            { model | fx = tickTiming dt timing |> Maybe.map Blinds |> Maybe.withDefault None }

        Overlay timing ->
            { model | fx = tickTiming dt timing |> Maybe.map Overlay |> Maybe.withDefault None }

        None ->
            model



-- WEBGL RENDERING


{-| Plain screen-space pixels (top-left origin, X right, Y down -- the
same logical camera-window space `projection` itself maps to clip space,
see `Main.elm`'s own `projection` builder) -- no `uv`, unlike
`Engine.Shaders.Vertex`: every vertex here samples the same flat
`Uniforms.color`, not a texture.
-}
type alias Vertex =
    { position : V2.Vec2 }


{-| No `cameraOffset`/`parallax` here -- see this module's own top-level
doc for why that absence is load-bearing, not an oversight.
-}
type alias Uniforms =
    { projection : Mat4
    , color : V4.Vec4
    }


vertexShader : Shader Vertex Uniforms {}
vertexShader =
    [glsl|

attribute vec2 position;
uniform mat4 projection;

void main () {
    gl_Position = projection * vec4(position, 0.0, 1.0);
}

|]


fragmentShader : Shader {} Uniforms {}
fragmentShader =
    [glsl|

precision mediump float;
uniform vec4 color;

void main () {
    gl_FragColor = color;
}

|]


{-| `avh4/elm-color`'s `Color.toRgba` already returns 0..1 floats -- the
exact range a `Math.Vector4.vec4` uniform needs, no separate conversion
table. `alpha` is supplied separately, not read off `color` itself --
`Overlay`'s own ramped alpha overrides whatever `color`'s own fixed
alpha is, `Blinds`' fully-opaque case just passes `1`.
-}
toGLColor : Color -> Float -> V4.Vec4
toGLColor color alpha =
    let
        { red, green, blue } =
            Color.toRgba color
    in
    V4.vec4 red green blue alpha


{-| One quad (two triangles) per blind row, batched into a single mesh --
same batching idiom `Engine.Scene.tilesMesh` already uses for a layer's
tiles. Same per-row math the old, pre-`Timing` version had (`
maxBlindHeight` = an even `blindCount`-way split of the screen,
`blindHeight` lerped by how far into `timing.duration` this frame is,
`timing.direction` flips which end it lerps from/to). Still rebuilt fresh
every frame (unlike `Engine.Scene`'s own layer meshes, now built once) --
only ever runs during a transition, so it hasn't been worth fixing yet.
-}
blindsMesh : Float -> Float -> Timing -> Mesh Vertex
blindsMesh width height timing =
    let
        fraction =
            (timing.duration - timing.timeout) / timing.duration

        maxBlindHeight =
            height / toFloat blindCount

        blindHeight =
            if timing.direction > 0 then
                Geometry.lerp 0 maxBlindHeight fraction

            else
                Geometry.lerp maxBlindHeight 0 fraction

        rowTriangles index =
            let
                top =
                    toFloat index * maxBlindHeight

                bottom =
                    top + blindHeight

                topLeft =
                    Vertex (V2.vec2 0 top)

                topRight =
                    Vertex (V2.vec2 width top)

                bottomLeft =
                    Vertex (V2.vec2 0 bottom)

                bottomRight =
                    Vertex (V2.vec2 width bottom)
            in
            [ ( topLeft, topRight, bottomRight ), ( topLeft, bottomRight, bottomLeft ) ]
    in
    List.range 0 (blindCount - 1)
        |> List.concatMap rowTriangles
        |> WebGL.triangles


{-| A single full-viewport quad -- unlike `blindsMesh`, `Overlay` never
splits the screen into rows: its own animation is a translucency ramp
(`overlayAlphaAt`, below), not a wipe, so the covered *area* never
changes, only its opacity.
-}
overlayMesh : Float -> Float -> Mesh Vertex
overlayMesh width height =
    let
        topLeft =
            Vertex (V2.vec2 0 0)

        topRight =
            Vertex (V2.vec2 width 0)

        bottomLeft =
            Vertex (V2.vec2 0 height)

        bottomRight =
            Vertex (V2.vec2 width height)
    in
    WebGL.triangles [ ( topLeft, topRight, bottomRight ), ( topLeft, bottomRight, bottomLeft ) ]


{-| `timing.direction > 0` (`fadeOut`) ramps 0 -> 1 (becoming covered);
`< 0` (`fadeIn`) ramps 1 -> 0 (becoming visible) -- same sign convention
`blindsMesh`'s own `direction` already uses.
-}
overlayAlphaAt : Timing -> Float
overlayAlphaAt timing =
    let
        fraction =
            (timing.duration - timing.timeout) / timing.duration
    in
    if timing.direction > 0 then
        Geometry.lerp 0 1 fraction

    else
        Geometry.lerp 1 0 fraction


{-| A sentinel comfortably above every real `Engine.Scene.layerZOrder`/
`objectZOrder`/Delores sort key (foreground layers top out around
`10000 + |zOrder|`) -- a scene fx must always draw last, being a
full-screen effect over literally everything else in the scene.
-}
fxZOrder : Int
fxZOrder =
    1000000


{-| `[]` for `None` -- zero draw calls when no effect is active. `width`/
`height` are the same logical camera-window dimensions `Main.elm`'s
`sceneView` already passes to `projection`; `projection` itself is that
exact same matrix, reused as-is (no camera offset to subtract here, so
nothing further needed to make this screen-fixed).
-}
entitiesWithZOrder : Mat4 -> Float -> Float -> SceneFx -> List ( Int, Entity )
entitiesWithZOrder projection width height fx =
    case fx of
        None ->
            []

        Blinds timing ->
            [ ( fxZOrder
              , WebGL.entityWith
                    [ Blend.add Blend.srcAlpha Blend.oneMinusSrcAlpha ]
                    vertexShader
                    fragmentShader
                    (blindsMesh width height timing)
                    { projection = projection, color = toGLColor backgroundColor 1 }
              )
            ]

        Overlay timing ->
            [ ( fxZOrder
              , WebGL.entityWith
                    [ Blend.add Blend.srcAlpha Blend.oneMinusSrcAlpha ]
                    vertexShader
                    fragmentShader
                    (overlayMesh width height)
                    { projection = projection, color = toGLColor backgroundColor (overlayAlphaAt timing) }
              )
            ]
