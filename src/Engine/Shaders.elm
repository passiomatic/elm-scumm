module Engine.Shaders exposing
    ( Uniforms
    , Vertex
    , ambientVec3
    , atlasSize
    , entityFor
    , fragmentShader
    , quad
    , toGL
    , vertexShader
    )

{-| The shared, textured-quad-on-an-atlas WebGL primitives -- factored
out of `Engine.Scene` (where all of this used to live). `Engine.Scene`'s
static tile layers use all of it (`quad`/`Vertex`/`vertexShader`/
`entityFor`); `Engine.Actor`'s own sprite rendering (its own unit-quad
mesh and vertex shader, see its "RENDERING (sprites)" section) reuses
`fragmentShader`, `atlasSize`, `toGL` and `ambientVec3`. One shared
module, not two copies of the same shaders.

**Deliberately not `Engine.SceneFx`'s home too** -- `SceneFx` needs its own,
genuinely different `Vertex`/`Uniforms`/shaders (flat-color quads, no
texture atlas, no `cameraOffset`/`parallax` at all), by its own explicit
design. Nothing here is meant to be a catch-all "every WebGL thing in
this codebase" module, just the one real, shared shape: a textured quad
sampled from a sprite-sheet atlas.
-}

import AltMath.Vector2 exposing (Vec2)
import Color exposing (Color)
import Engine.SpriteSheet exposing (FrameGeometry)
import Math.Matrix4 exposing (Mat4)
import Math.Vector2 as V2
import Math.Vector3 as V3 exposing (Vec3)
import WebGL exposing (Entity, Mesh, Shader)
import WebGL.Settings.Blend as Blend
import WebGL.Texture exposing (Texture)


{-| One vertex: `position` is plain room-space pixels (top-left origin,
X right, Y down), *before* camera/parallax is applied -- that happens in
`vertexShader`, driven by `Uniforms.cameraOffset`/`.parallax`, so the
same static mesh works for every frame regardless of where the camera
currently is. `uv` is normalized (0..1) texture-atlas coordinates,
precomputed to point at this vertex's own corner of its frame's packed
rect (see `quad`).

Uses `Math.Vector2.Vec2` (`elm-explorations/linear-algebra`), not this
codebase's own `AltMath.Vector2.Vec2` -- WebGL meshes/uniforms require
the former. `toGL` is the one place these two math packages meet,
matching this project's "engine-wide math type stays as-is, convert only
at the WebGL boundary" decision.
-}
type alias Vertex =
    { position : V2.Vec2
    , uv : V2.Vec2
    }


{-| `projection` is a plain orthographic matrix mapping room-space pixels
(post camera/parallax) to clip space -- see `Main.elm`'s own projection
builder for why `top`/`bottom` are swapped (flips Y so "down" stays
"down" instead of WebGL's own Y-up clip space). `cameraOffset`/
`parallax` together compute `-camera.x * layer.parallax` in the vertex
shader. `atlas` is the loaded sprite-sheet texture every entity built
here samples from. `ambientColor` is the current room's own `Scene.
ambientLight`, converted once at the WebGL boundary (`ambientVec3`) --
see `fragmentShader`'s own doc for how it's applied.
-}
type alias Uniforms =
    { projection : Mat4
    , cameraOffset : V2.Vec2
    , parallax : Float
    , atlas : Texture
    , ambientColor : Vec3
    }


vertexShader : Shader Vertex Uniforms { vUv : V2.Vec2 }
vertexShader =
    [glsl|

attribute vec2 position;
attribute vec2 uv;
uniform mat4 projection;
uniform vec2 cameraOffset;
uniform float parallax;
varying vec2 vUv;

void main () {
    vec2 screenPosition = position - cameraOffset * parallax;
    gl_Position = projection * vec4(screenPosition, 0.0, 1.0);
    vUv = uv;
}

|]


{-| Textured-quad sampling, tinted by the current room's own ambient light
-- confirmed directly against the real reference engine's own shader
(`engines/twp/lighting.cpp`'s real fragment shader, fetched via `gh api`):
a plain multiplicative tint on the sampled RGB, alpha untouched, clamped
to `1.0` per channel (matches the real shader's own `min` -- defensive:
nothing this engine authors can exceed white today, but this is exactly
where a future point-light's own additive contribution would join the
same clamp, unmodified). Standard alpha blending (`entityFor`'s own
`Blend.add` setting) makes a trimmed frame's transparent padding actually
transparent instead of opaque black/white, same as before this existed.

Typed with an extensible record (only the two uniforms it actually reads)
rather than `Uniforms` itself, so `Engine.Actor`'s own sprite vertex
shader, with its own wider uniforms record, can pair with it too.
-}
fragmentShader : Shader {} { u | atlas : Texture, ambientColor : Vec3 } { vUv : V2.Vec2 }
fragmentShader =
    [glsl|

precision mediump float;
uniform sampler2D atlas;
uniform vec3 ambientColor;
varying vec2 vUv;

void main () {
    vec4 texColor = texture2D(atlas, vUv);
    gl_FragColor = vec4(texColor.rgb * min(ambientColor, vec3(1.0, 1.0, 1.0)), texColor.a);
}

|]


{-| `AltMath.Vector2.Vec2` -> `Math.Vector2.Vec2` -- the one conversion
any caller here needs (`Uniforms.cameraOffset`); every other type stays
`AltMath` all the way through, matching this project's "engine-wide math
type stays as-is, convert only at the WebGL boundary" decision.
-}
toGL : Vec2 -> V2.Vec2
toGL v =
    V2.vec2 v.x v.y


{-| `Color` (`avh4/elm-color`, `Scene.ambientLight`'s own field type) ->
the plain `(r, g, b)` triple `ambientColor`'s uniform needs -- the other
half of `toGL`'s own "convert only at the WebGL boundary" rule, kept as
its own testable function since GLSL itself can't be unit-tested but this
conversion can be. Drops alpha: an ambient tint has no transparency of
its own to contribute, `fragmentShader`'s own multiply only ever touches
RGB.
-}
ambientVec3 : Color -> Vec3
ambientVec3 color =
    let
        { red, green, blue } =
            Color.toRgba color
    in
    V3.vec3 red green blue


entityFor : Mat4 -> Vec2 -> Float -> Color -> Texture -> Mesh Vertex -> Entity
entityFor projection camera parallax ambientColor atlas mesh =
    WebGL.entityWith
        [ Blend.add Blend.srcAlpha Blend.oneMinusSrcAlpha ]
        vertexShader
        fragmentShader
        mesh
        { projection = projection
        , cameraOffset = toGL camera
        , parallax = parallax
        , atlas = atlas
        , ambientColor = ambientVec3 ambientColor
        }


atlasSize : Texture -> ( Float, Float )
atlasSize atlas =
    let
        ( width, height ) =
            WebGL.Texture.size atlas
    in
    ( toFloat width, toFloat height )


{-| Builds both triangles of one frame's quad, in room-space pixels, with
UV coordinates pointing at that frame's own packed rect in the atlas.
`origin` is the quad's own top-left corner *before* the frame's own
`offset` (its trim position within its `sourceSize` canvas) -- its
caller (`Engine.Scene.tilesMesh`) passes a tile's running X position; a
frame is drawn at `offset` inside whatever local origin was passed.

UV math: an atlas pixel `(px, py)` (top-left origin, Y-down, exactly
what `frame.x`/`.y` already are) becomes `(px / atlasWidth, 1 - py /
atlasHeight)` -- the `1 -` is not a bug, it's `Engine.Assets.fetchTexture`'s
own `flipY = True` talking: the loaded texture's row 0 (`v = 0`) is the
*bottom* of the original image, so a pixel measured from the *top* needs
its V coordinate inverted to land on the right texel.

Triangle winding isn't controlled for (no backface culling is enabled
anywhere this is used), so it doesn't matter which diagonal splits the
quad or which order each triangle's three corners come in.

No mirroring here: tiles never flip. Sprite flipping lives in
`Engine.Sprite.spriteRects`.
-}
quad : Float -> Float -> Float -> Float -> FrameGeometry -> List ( Vertex, Vertex, Vertex )
quad atlasWidth atlasHeight originX originY geometry =
    let
        left =
            originX + geometry.offset.x

        top =
            originY + geometry.offset.y

        right =
            left + geometry.frame.width

        bottom =
            top + geometry.frame.height

        uvAt atlasX atlasY =
            V2.vec2 (atlasX / atlasWidth) (1 - atlasY / atlasHeight)

        uvLeftX =
            geometry.frame.x

        uvRightX =
            geometry.frame.x + geometry.frame.width

        topLeft =
            { position = V2.vec2 left top, uv = uvAt uvLeftX geometry.frame.y }

        topRight =
            { position = V2.vec2 right top, uv = uvAt uvRightX geometry.frame.y }

        bottomLeft =
            { position = V2.vec2 left bottom, uv = uvAt uvLeftX (geometry.frame.y + geometry.frame.height) }

        bottomRight =
            { position = V2.vec2 right bottom, uv = uvAt uvRightX (geometry.frame.y + geometry.frame.height) }
    in
    [ ( topLeft, topRight, bottomRight ), ( topLeft, bottomRight, bottomLeft ) ]
