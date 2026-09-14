module Fx exposing (Fx, blindsDown, blindsUp, entitiesWithZOrder, none, update)

{-| Full-screen room-transition effects ("blinds" wipe), rendered as real
WebGL `Entity` values -- `entitiesWithZOrder` slots straight into the same
combined, sorted entity list `Main.elm`'s `sceneView` already builds from
`Engine.Scene.entitiesWithZOrder`/`deloresEntity`, the last real-game
visual to move off the old `Canvas` renderer.

Deliberately its own small shader pair, not a reuse of
`Engine.Shaders`' textured one: a blind is a flat color, no atlas/UV
needed, and -- the actual point -- `Uniforms` here carries no
`cameraOffset`/`parallax` at all, unlike `Engine.Shaders.Uniforms`. That
absence is what makes this screen-fixed (matching `Hud.render`'s own
screen-fixed Canvas transform) rather than scrolling with the room the
way `Engine.Scene`'s own entities correctly do -- discovered while
porting this: the old `Canvas.rect`-based `render` was drawn inside the
same viewport-translated group as room content, so on a room wide/tall
enough to actually pan, the blinds would only have covered the sub-rect
near room-origin, not the true visible window. Never observed live
(Diner fits every browser width tried so far, so `Viewport.translation`
has stayed zero), but wrong regardless -- fixed here rather than carried
forward, since a dedicated shader makes "screen-fixed" the natural
outcome instead of something to remember to special-case.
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


blindsDuration =
    0.4


blindCount =
    8


type Fx
    = Blinds Int Float
    | None


blindsUp : Fx
blindsUp =
    Blinds -1 blindsDuration


blindsDown : Fx
blindsDown =
    Blinds 1 blindsDuration


none : Fx
none =
    None


update : Float -> { a | fx : Fx, runLock : Int } -> { a | fx : Fx, runLock : Int }
update dt model =
    case model.fx of
        Blinds dir timeout ->
            if timeout > 0 then
                { model
                    | fx = Blinds dir (timeout - dt)
                }

            else
                { model
                    | fx = None
                    , runLock = model.runLock - 1
                }

        None ->
            model



-- WEBGL RENDERING


{-| Plain screen-space pixels (top-left origin, X right, Y down -- the
same logical camera-window space `projection` itself maps to clip space,
see `Main.elm`'s own `projection` builder) -- no `uv`, unlike
`Engine.Shaders.Vertex`: every vertex of a blinds mesh samples the same
flat `Uniforms.color`, not a texture.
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
table.
-}
toGLColor : Color -> V4.Vec4
toGLColor color =
    let
        { red, green, blue, alpha } =
            Color.toRgba color
    in
    V4.vec4 red green blue alpha


{-| One quad (two triangles) per blind row, batched into a single mesh --
same batching idiom `Engine.Scene.tilesMesh` already uses for a layer's
tiles. Same per-row math the old `Canvas`-based `render` had (`
maxBlindHeight` = an even `blindCount`-way split of the screen,
`blindHeight` lerped by how far into `blindsDuration` this frame is,
direction flips which end it lerps from/to). Rebuilt fresh every frame
-- correctness first, matching `Engine.Scene.entitiesWithZOrder`'s own
stated precedent for WebGL meshes in this codebase.
-}
blindsMesh : Float -> Float -> Int -> Float -> Mesh Vertex
blindsMesh width height dir timeout =
    let
        fraction =
            (blindsDuration - timeout) / blindsDuration

        maxBlindHeight =
            height / toFloat blindCount

        blindHeight =
            if dir > 0 then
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


{-| A sentinel comfortably above every real `Engine.Scene.layerZOrder`/
`objectZOrder`/Delores sort key (foreground layers top out around
`10000 + |zOrder|`) -- Fx must always draw last, being a full-screen wipe
over literally everything else in the scene.
-}
fxZOrder : Int
fxZOrder =
    1000000


{-| `[]` for `None` -- zero draw calls when no effect is active, cheaper
than the old `Canvas.shapes [] []` no-op. `width`/`height` are the same
logical camera-window dimensions `Main.elm`'s `sceneView` already passes
to `projection`; `projection` itself is that exact same matrix, reused
as-is (no camera offset to subtract here, so nothing further needed to
make this screen-fixed).
-}
entitiesWithZOrder : Mat4 -> Float -> Float -> Fx -> List ( Int, Entity )
entitiesWithZOrder projection width height fx =
    case fx of
        None ->
            []

        Blinds dir timeout ->
            [ ( fxZOrder
              , WebGL.entityWith
                    [ Blend.add Blend.srcAlpha Blend.oneMinusSrcAlpha ]
                    vertexShader
                    fragmentShader
                    (blindsMesh width height dir timeout)
                    { projection = projection, color = toGLColor backgroundColor }
              )
            ]
