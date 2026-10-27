module Engine.SceneFx exposing
    ( SceneFx
    , coverAmount
    , entitiesWithZOrder
    , flash
    , none
    , transition
    , update
    )

{-| Whole-_scene_ screen effects ("blinds" wipe, black-overlay fade,
color flash), rendered as real WebGL `Entity` values --
`entitiesWithZOrder` slots straight into the same combined, sorted
entity list `Main.elm`'s `sceneView` already builds from
`Engine.Scene.entitiesWithZOrder`/`Engine.Actor.toEntity`. Named
`SceneFx`, not the bare `Fx` this module
used to be (a top-level, non-`Engine`-namespaced module) -- moved under
`Engine.*` now that it's driven directly by an `Engine.Scene` native
(`Scene.transition`), matching every other engine-internal module's own
home (`Engine.Actor`, `Engine.Scene`, ...); "SceneFx"
itself reads unambiguously as "an effect over an entire rendered scene"
rather than some more general effects concept.

Script-triggered only, via `Scene.transition(name, time)` and
`Scene.flash(color, time)` (`Engine.Natives.Scene`): nothing here fires
by itself, as in DeloresDev and TWP, where ordinary scene travel has no
transition of its own. A script waits out an effect with
`Thread.wait_for`.

A cover holds: `"fade_out"` and `"blinds_down"` leave the screen covered,
through scene changes too, until `"fade_in"` or `"blinds_up"` reveals it,
as DeloresDev's `overlayColor` stays until it's changed (`doOpening`
fades to black, then enters TitleCards with the screen still black).
DeloresDev's overlay is only ever black or clear, so `"fade_out"` and
`"fade_in"` are its `overlayColorTo(COLOR_BLACK/COLOR_NONE, time)`, and a
time of 0 its `overlayColor`. A flash shares the one slot: it starts and
ends by itself, and DeloresDev never flashes a covered screen.

Deliberately its own small shader pair, not a reuse of the textured ones
in `Engine.Scene`/`Engine.Sprite`: an effect here is a flat color, no
atlas/UV needed, and -- the actual point -- `Uniforms` here carries no
`cameraOffset`/`parallax` at all, unlike theirs. That
absence is what makes this screen-fixed rather than scrolling with the
scene the way `Engine.Scene`'s own entities correctly do.

-}

import Color exposing (Color)
import Math.Matrix4 exposing (Mat4)
import Math.Vector2 as V2
import Math.Vector4 as V4
import WebGL exposing (Entity, Mesh, Shader)
import WebGL.Settings.Blend as Blend


{-| What the blinds are drawn in. A fade is black, DeloresDev's
`COLOR_BLACK`.
-}
backgroundColor : Color
backgroundColor =
    Color.rgb (26 / 255) (39 / 255) (59 / 255)


blindCount =
    8


{-| How a cover covers the screen: a black fade, or blinds closing over
it (our own, not DeloresDev's).
-}
type Cover
    = Fade
    | Blinds


{-| An amount moving from `from` to `to` over `duration` seconds,
`elapsed` of them gone: how much of the screen a cover covers (0 clear,
1 covered), or how strong a flash still is.
-}
type alias Ramp =
    { from : Float
    , to : Float
    , duration : Float
    , elapsed : Float
    }


{-| `Covering` is a cover on its way to `to`, or holding there once it's
covered; a cover that has revealed the screen is `None`. `Flash` is
DeloresDev's `overlayFlashColor(color, time)`: `color` at its own alpha,
fading to clear (the camera's shot, `Items.zak`). The docs only say it
"flashes an overlay color for time seconds"; the fade is our choice.

`Covering Fade` is a flat-color translucency ramp, not a cross-fade
between two rendered frames, as DeloresDev's `overlayColorTo` is (TWP's
`roomFade` cross-fades; this engine has no render pipeline for that).
-}
type SceneFx
    = Covering Cover Ramp
    | Flash Color Ramp
    | None


none : SceneFx
none =
    None


{-| The effect `Scene.transition(name, time)` starts over `current`:
`"fade_out"`/`"blinds_down"` cover the screen, `"fade_in"`/`"blinds_up"`
reveal it, from however much `current` covers, over `time` seconds, at
once for 0. Revealing a clear screen stops a cover just started, and
otherwise leaves `current` as it is, a flash included. `Nothing` for any
other name: the one place effect names live.
-}
transition : String -> Float -> SceneFx -> Maybe SceneFx
transition name time current =
    let
        from =
            coverAmount current

        toward cover target =
            if from == 0 && target == 0 then
                case current of
                    Covering _ _ ->
                        None

                    _ ->
                        current

            else
                advance 0 cover { from = from, to = target, duration = max 0 time, elapsed = 0 }
    in
    case name of
        "blinds_down" ->
            Just (toward Blinds 1)

        "blinds_up" ->
            Just (toward Blinds 0)

        "fade_out" ->
            Just (toward Fade 1)

        "fade_in" ->
            Just (toward Fade 0)

        _ ->
            Nothing


{-| `Scene.flash`'s effect: `color` fading to clear over `time`.
-}
flash : Color -> Float -> SceneFx
flash color time =
    Flash color { from = 1, to = 0, duration = time, elapsed = 0 }


{-| How much of the screen a cover covers right now: 0 when nothing does.
A flash isn't a cover.
-}
coverAmount : SceneFx -> Float
coverAmount fx =
    case fx of
        Covering _ ramp ->
            rampAmount ramp

        Flash _ _ ->
            0

        None ->
            0


rampAmount : Ramp -> Float
rampAmount ramp =
    if ramp.elapsed >= ramp.duration then
        ramp.to

    else
        lerp ramp.from ramp.to (ramp.elapsed / ramp.duration)


{-| A cover `dt` seconds on: once there, it holds when covering, and is
gone when revealing.
-}
advance : Float -> Cover -> Ramp -> SceneFx
advance dt cover ramp =
    let
        next =
            { ramp | elapsed = min ramp.duration (ramp.elapsed + dt) }
    in
    if next.elapsed >= next.duration && next.to == 0 then
        None

    else
        Covering cover next


update : Float -> { a | fx : SceneFx } -> { a | fx : SceneFx }
update dt model =
    case model.fx of
        Covering cover ramp ->
            { model | fx = advance dt cover ramp }

        Flash color ramp ->
            if ramp.elapsed + dt >= ramp.duration then
                { model | fx = None }

            else
                { model | fx = Flash color { ramp | elapsed = ramp.elapsed + dt } }

        None ->
            model



-- WEBGL RENDERING


{-| Plain screen-space pixels (top-left origin, X right, Y down -- the
same logical camera-window space `projection` itself maps to clip space,
see `Main.elm`'s own `projection` builder) -- no `uv`, unlike
`Engine.Scene`'s layer vertices: every vertex here samples the same flat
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
a fade's ramped alpha overrides whatever `color`'s own fixed alpha is,
the blinds' fully-opaque case just passes `1`.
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
tiles: `blindCount` even rows, each drawn `amount` of its full height
(0 open, 1 closed). Rebuilt every frame while a cover is on screen, which
hasn't been worth fixing yet.
-}
blindsMesh : Float -> Float -> Float -> Mesh Vertex
blindsMesh width height amount =
    let
        maxBlindHeight =
            height / toFloat blindCount

        blindHeight =
            maxBlindHeight * amount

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


{-| A single full-viewport quad, for a fade and a flash: unlike the
blinds, they change only the opacity, never the covered area.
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
    let
        entity mesh color alpha =
            [ ( fxZOrder
              , WebGL.entityWith
                    [ Blend.add Blend.srcAlpha Blend.oneMinusSrcAlpha ]
                    vertexShader
                    fragmentShader
                    mesh
                    { projection = projection, color = toGLColor color alpha }
              )
            ]
    in
    case fx of
        None ->
            []

        Covering Blinds ramp ->
            entity (blindsMesh width height (rampAmount ramp)) backgroundColor 1

        Covering Fade ramp ->
            entity (overlayMesh width height) Color.black (rampAmount ramp)

        Flash color ramp ->
            entity (overlayMesh width height) color ((Color.toRgba color).alpha * rampAmount ramp)


{-| Linearly interpolates from `start` to `end` by `fraction` (0..1).
-}
lerp : Float -> Float -> Float -> Float
lerp start end fraction =
    (end - start) * fraction + start
