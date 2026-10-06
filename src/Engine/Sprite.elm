module Engine.Sprite exposing (spriteRects, toEntity)

{-| Textured sprite rendering: one frame of a sprite sheet, drawn as the
same shared `unitQuad` mesh placed and cropped entirely by uniforms
(`SpriteUniforms`). The mesh never changes, so `elm-explorations/webgl`
uploads it to the GPU once: its buffer cache is keyed by mesh *identity*
(a `WeakMap`, `Elm/Kernel/WebGL.js`), and a mesh built fresh per frame
misses that cache every time and re-uploads.

Shared by `Engine.Actor` (every actor/object frame, in room space) and
`Engine.Ui.Inventory` (inventory icons, in screen space) -- neither owns it.
`Engine.Shaders` keeps the tile/quad plumbing `Engine.Scene`'s static
layer meshes use, plus the fragment shader both share.
-}

import AltMath.Vector2 exposing (Vec2)
import Color exposing (Color)
import Engine.Shaders as Shaders
import Engine.SpriteSheet exposing (FrameGeometry)
import Math.Matrix4 exposing (Mat4)
import Math.Vector2 as V2
import Math.Vector3 exposing (Vec3)
import Math.Vector4 as V4 exposing (Vec4)
import WebGL exposing (Entity, Mesh, Shader)
import WebGL.Settings.Blend as Blend
import WebGL.Texture exposing (Texture)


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


{-| `Shaders.Uniforms`' five fields (same names and types, so
`Shaders.fragmentShader` pairs with `spriteVertexShader` unchanged) plus
the per-sprite placement: `destRect` (left, top, width, height -- room
px, unscaled), `uvRect` (u/v at the top-left corner, then u/v at the
bottom-right -- flip already applied), and the `scale` + `pivot` it
grows/shrinks around.
-}
type alias SpriteUniforms =
    { projection : Mat4
    , cameraOffset : V2.Vec2
    , parallax : Float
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
uniform float parallax;
uniform vec4 destRect;
uniform vec4 uvRect;
uniform vec2 pivot;
uniform float scale;
varying vec2 vUv;

void main () {
    vec2 local = destRect.xy + corner * destRect.zw;
    vec2 world = pivot + (local - pivot) * scale;
    gl_Position = projection * vec4(world - cameraOffset * parallax, 0.0, 1.0);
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
`Engine.Assets.fetchTexture`'s own `flipY = True` (same math as
`Shaders.quad`). `flip` mirrors the frame inside its `sourceSize` box:
the packed `frame` moves to the mirrored offset (`sourceSize.x - offset.x -
frame.width` from the box's left edge), and the left and right corners
sample each other's `u`. Mirroring only the pixels would leave an
asymmetrically trimmed frame on the wrong side of the box, off by a
different amount each frame -- a walk cycle's body visibly shakes facing
left (DeloresDev has no `_left` art, only a runtime mirror of `_right`:
see `Engine.Actor.poseSuffix`).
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
`center` (the sprite's geometric center, `actor.position`).

`scale` (1.0 = no change) grows/shrinks the sprite around `pivot`, not
`center` -- for a real actor `pivot` is its anchor (`Engine.Actor.absAnchor`, the
"feet", `sourceSize.y / 2` below `center` for the default bottom-center
ratio). Scaling around `center` instead drags the feet up by
`(sourceSize.y / 2) * (1 - scale)` pixels, visibly detaching a scaled
actor from the floor/doorway she's standing on -- confirmed live.
A room object is always drawn at `scale = 1.0` (`Engine.Actor.renderScale`),
where `pivot` makes no difference. The transform itself runs in `spriteVertexShader`.
-}
toEntity : Mat4 -> Vec2 -> Color -> Texture -> Vec2 -> Vec2 -> Float -> Bool -> FrameGeometry -> Entity
toEntity projection camera ambientColor atlas center pivot scale flip geometry =
    let
        ( atlasWidth, atlasHeight ) =
            Shaders.atlasSize atlas

        rects =
            spriteRects atlasWidth atlasHeight center flip geometry
    in
    WebGL.entityWith
        [ Blend.add Blend.srcAlpha Blend.oneMinusSrcAlpha ]
        spriteVertexShader
        Shaders.fragmentShader
        unitQuad
        { projection = projection
        , cameraOffset = Shaders.toGL camera
        , parallax = 1
        , atlas = atlas
        , ambientColor = Shaders.ambientVec3 ambientColor
        , destRect = rects.destRect
        , uvRect = rects.uvRect
        , pivot = Shaders.toGL pivot
        , scale = scale
        }
