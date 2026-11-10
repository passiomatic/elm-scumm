module Engine.Sprite exposing (alphaBlend, spriteRects, toEntity)

{-| A sprite: one frame of a sprite sheet, drawn on screen
(`toEntity`). The shared building block for everything drawn one frame
at a time: actors and scene objects (`Engine.Actor`, in scene space),
inventory icons (`Engine.Ui.Inventory`, in screen space), and later other
UI buttons. A scene's own tile layers aren't sprites: `Engine.Scene`
draws those itself.

Every sprite is the same `unitQuad` mesh, placed and cropped entirely by
uniforms (`SpriteUniforms`). The mesh never changes, so
`elm-explorations/webgl` uploads it to the GPU once: its buffer cache is
keyed by mesh _identity_ (a `WeakMap`, `Elm/Kernel/WebGL.js`), and a mesh
built fresh per frame misses that cache every time and re-uploads.

-}

import AltMath.Vector2 exposing (Vec2)
import Color exposing (Color)
import Engine.SpriteSheet exposing (FrameGeometry)
import Math.Matrix4 exposing (Mat4)
import Math.Vector2 as V2
import Math.Vector3 as V3 exposing (Vec3)
import Math.Vector4 as V4 exposing (Vec4)
import WebGL exposing (Entity, Mesh, Shader)
import WebGL.Settings exposing (Setting)
import WebGL.Settings.Blend as Blend
import WebGL.Texture exposing (Texture)


{-| How everything on the scene blends with what's behind it: colors by
the source's alpha (standard "over" blending), and the canvas's own
alpha by `one, oneMinusSrcAlpha`, so the canvas stays opaque wherever
something opaque is behind. Blending alpha like the colors left it
partly transparent under any semi-transparent pixel (a pixel at 70%
left it 79% opaque), and the browser mixed in the page behind the
canvas: a darkness layer came out at 40%, and a red page showed
through. Where nothing is drawn, the canvas stays clear, as before.
-}
alphaBlend : Setting
alphaBlend =
    Blend.custom
        { r = 0
        , g = 0
        , b = 0
        , a = 0
        , color = Blend.customAdd Blend.srcAlpha Blend.oneMinusSrcAlpha
        , alpha = Blend.customAdd Blend.one Blend.oneMinusSrcAlpha
        }


{-| One corner of the unit quad, `(0,0)` top-left to `(1,1)` bottom-right.
A record even with one field: `elm-explorations/webgl` binds mesh data to
GLSL `attribute`s by field name (`corner` here), so a bare `Vec2` can't be
a vertex.
-}
type alias SpriteVertex =
    { corner : V2.Vec2 }


{-| Must stay a top-level constant -- evaluated once, one JS object for
the program's whole lifetime. Built inside a `let` or a function instead,
it would be a new mesh every frame again, defeating the whole point.
-}
unitQuad : Mesh SpriteVertex
unitQuad =
    let
        at x y =
            SpriteVertex (V2.vec2 x y)
    in
    WebGL.triangles
        [ ( at 0 0, at 1 0, at 1 1 )
        , ( at 0 0, at 1 1, at 0 1 )
        ]


{-| The camera (`projection`, `cameraOffset`: how far the camera has
moved the sprite's layer, its parallax already applied), the atlas and
the scene's ambient light, plus the per-sprite placement: `destRect` (left, top, width, height -- scene
px, unscaled), `uvRect` (u/v at the top-left corner, then u/v at the
bottom-right -- flip already applied), and the `scale` + `pivot` it
grows/shrinks around.
-}
type alias SpriteUniforms =
    { projection : Mat4
    , cameraOffset : V2.Vec2
    , atlas : Texture
    , ambientColor : Vec3
    , destRect : Vec4
    , uvRect : Vec4
    , pivot : V2.Vec2
    , scale : Float
    }


spriteVertexShader : Shader SpriteVertex SpriteUniforms { vUv : V2.Vec2 }
spriteVertexShader =
    [glsl|

attribute vec2 corner;
uniform mat4 projection;
uniform vec2 cameraOffset;
uniform vec4 destRect;
uniform vec4 uvRect;
uniform vec2 pivot;
uniform float scale;
varying vec2 vUv;

void main () {
    vec2 local = destRect.xy + corner * destRect.zw;
    vec2 world = pivot + (local - pivot) * scale;
    gl_Position = projection * vec4(world - cameraOffset, 0.0, 1.0);
    vUv = mix(uvRect.xy, uvRect.zw, corner);
}

|]


{-| Where a frame lands (`destRect`) and which atlas pixels it samples
(`uvRect`) -- the CPU half of `toEntity`, pure so it can be tested.

`destRect`: the frame's own `sourceSize` box is centered on `center`, and
the packed (trimmed) `frame` sits at `offset` inside it -- see
`Engine.SpriteSheet.FrameGeometry`'s own doc.

`uvRect`: an atlas pixel `(px, py)` (top-left origin, Y-down) becomes
`(px / atlasWidth, 1 - py / atlasHeight)` -- the `1 -` matches
`Engine.Assets.fetchTexture`'s own `flipY = True`. `flip` mirrors the frame inside its `sourceSize` box:
the packed `frame` moves to the mirrored offset (`sourceSize.x - offset.x -
frame.width` from the box's left edge), and the left and right corners
sample each other's `u`. Mirroring only the pixels would leave an
asymmetrically trimmed frame on the wrong side of the box, off by a
different amount each frame -- a walk cycle's body visibly shakes facing
left (DeloresDev has no `_left` art, only a runtime mirror of `_right`:
see `Engine.Animation.suffix`).

-}
spriteRects : Float -> Float -> Vec2 -> Bool -> FrameGeometry -> { destRect : Vec4, uvRect : Vec4 }
spriteRects atlasWidth atlasHeight center flip geometry =
    let
        left =
            if flip then
                center.x + geometry.sourceSize.x / 2 - geometry.offset.x - geometry.frame.width

            else
                center.x - geometry.sourceSize.x / 2 + geometry.offset.x

        top =
            center.y - geometry.sourceSize.y / 2 + geometry.offset.y

        uLeftEdge =
            geometry.frame.x / atlasWidth

        uRightEdge =
            (geometry.frame.x + geometry.frame.width) / atlasWidth

        ( uAtLeft, uAtRight ) =
            if flip then
                ( uRightEdge, uLeftEdge )

            else
                ( uLeftEdge, uRightEdge )
    in
    { destRect = V4.vec4 left top geometry.frame.width geometry.frame.height
    , uvRect =
        V4.vec4 uAtLeft
            (1 - geometry.frame.y / atlasHeight)
            uAtRight
            (1 - (geometry.frame.y + geometry.frame.height) / atlasHeight)
    }


{-| One entity for a single frame, its `sourceSize` box centered on
`center` (the sprite's geometric center, `actor.position`). `camera` is how
far the camera has moved the layer the sprite is on: the camera's
translation times the layer's parallax (`Engine.Game.cameraOffsetFor`).

`scale` (1.0 = no change) grows/shrinks the sprite around `pivot`, not
`center` -- for a real actor `pivot` is its anchor (`Engine.Actor.absAnchor`, the
"feet", 45px below `center` on a 64x100 costume with the default anchor).
Scaling around `center` instead drags the feet up by
`45 * (1 - scale)` pixels, visibly detaching a scaled
actor from the floor/doorway she's standing on -- confirmed live.
A scene object is always drawn at `scale = 1.0` (`Engine.Actor.renderScale`),
where `pivot` makes no difference. The transform itself runs in `spriteVertexShader`.

-}
toEntity : Mat4 -> Vec2 -> Color -> Texture -> Vec2 -> Vec2 -> Float -> Bool -> FrameGeometry -> Entity
toEntity projection camera ambientColor atlas center pivot scale flip geometry =
    let
        ( atlasWidth, atlasHeight ) =
            atlasSize atlas

        rects =
            spriteRects atlasWidth atlasHeight center flip geometry
    in
    WebGL.entityWith
        [ alphaBlend ]
        spriteVertexShader
        fragmentShader
        unitQuad
        { projection = projection
        , cameraOffset = toGL camera
        , atlas = atlas
        , ambientColor = ambientVec3 ambientColor
        , destRect = rects.destRect
        , uvRect = rects.uvRect
        , pivot = toGL pivot
        , scale = scale
        }


{-| Textured-quad sampling, tinted by the current scene's own ambient light
-- confirmed directly against the real reference engine's own shader
(`engines/twp/lighting.cpp`'s real fragment shader, fetched via `gh api`):
a plain multiplicative tint on the sampled RGB, alpha untouched, clamped
to `1.0` per channel (matches the real shader's own `min` -- defensive:
nothing this engine authors can exceed white today, but this is exactly
where a future point-light's own additive contribution would join the
same clamp, unmodified). Standard alpha blending (`toEntity`'s
`Blend.add` setting) makes a trimmed frame's transparent padding actually
transparent instead of opaque black/white, same as before this existed.
-}
fragmentShader : Shader {} SpriteUniforms { vUv : V2.Vec2 }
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
the uniforms need (`cameraOffset`, `pivot`); every other type stays
`AltMath` all the way through, matching this project's "engine-wide math
type stays as-is, convert only at the WebGL boundary" decision.
-}
toGL : Vec2 -> V2.Vec2
toGL v =
    V2.vec2 v.x v.y


{-| `Color` (`avh4/elm-color`, the tint `Engine.Lighting.tintAt` gives) ->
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


atlasSize : Texture -> ( Float, Float )
atlasSize atlas =
    let
        ( width, height ) =
            WebGL.Texture.size atlas
    in
    ( toFloat width, toFloat height )
