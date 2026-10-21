module Engine.Camera exposing
    ( Camera
    , at
    , follow
    , forScene
    , init
    , screenHeight
    , screenWidth
    , translation
    , update
    )

{-| The camera: a "window" into a scene, which scrolls within it.

It stores where the camera is centered, always clamped to the scene, like
TWP's `Camera::_pos` (`engines/twp/camera.cpp`), and one of DeloresDev's two
camera modes:

  - `Follow`: `cameraFollow(actor)`, the camera tracks an actor;
  - `WithPosition`: `cameraAt(point)`, the camera is parked at a point and
    follows nobody (TWP's `cameraAt` calls `follow(nullptr)` first).

DeloresDev's docs: "The camera in a room is centered on the point, actor, or
object it is tracking."

-}

import AltMath.Vector2 as Vec2 exposing (Vec2, vec2)
import Dict exposing (Dict)
import Engine exposing (ActorId)
import Engine.Actor as Actor exposing (Actor)


{-| The game's screen in real pixels: DeloresDev's own window, 1280x720
(16:9). Fixed, like the real game's: the WebGL canvas is always this
size, whatever the browser window's.
-}
screenWidth : Float
screenWidth =
    1280


screenHeight : Float
screenHeight =
    720


{-| How fast a following camera eases toward the actor's feet (`update`):
each second it covers this many times the remaining distance, so the gap
shrinks to about a third every 0.26 s. Measured from a recording of
DeloresDev's MainStreet (2026-10-16, `camera-run.mp4`): after each of three
stops, the gap shrank at 3.92, 3.75 and 3.81 per second. 3.85 is also what
moving 1/16 of the gap per 60 fps frame gives, which DeloresDev may well
do. TWP's (`Camera::update`) is 1 per second, about four times slower.
-}
followRate : Float
followRate =
    3.85


{-| How close, in scene pixels, a following camera's center has to come to
the actor's feet, on an axis, to stop easing toward them (`update`). TWP's
camera never stops: it keeps creeping by ever smaller steps, which shows
as the odd one-pixel shift long after she stopped. DeloresDev's does stop:
in the recording (`followRate`), it holds still within a second of each
stop. 1 px is what TWP's own `Camera::update` counts as having reached an
actor (`fabs(pos - x) < 1`).
-}
settleDistance : Float
settleDistance =
    1


type alias Camera =
    { width : Float
    , height : Float
    , maxDeltaX : Float
    , maxDeltaY : Float
    , center : Vec2
    , mode : Mode
    }


type Mode
    = Follow ActorId
    | WithPosition Vec2


{-| The camera over a scene of `size` drawn at `pixelScale`: the screen
divided by the scale, in scene pixels. Every scene is authored so that its
full height fits (`size.y * pixelScale` is 720); a wider one pans
horizontally, a narrower one just fits. Parked at the scene's center.
-}
forScene : Int -> Vec2 -> Camera
forScene pixelScale size =
    init (screenWidth / toFloat pixelScale) (screenHeight / toFloat pixelScale) size.x size.y


{-| A camera of `width`x`height` (scene-space pixels) over a scene of
`sceneWidth`x`sceneHeight`, parked at the scene's center.
-}
init : Float -> Float -> Float -> Float -> Camera
init width height sceneWidth sceneHeight =
    { width = width
    , height = height
    , maxDeltaX = maxDelta sceneWidth width
    , maxDeltaY = maxDelta sceneHeight height
    , center = vec2 (sceneWidth / 2) (sceneHeight / 2)
    , mode = WithPosition (vec2 (sceneWidth / 2) (sceneHeight / 2))
    }
        |> clampCenter


{-| The scene's own dimension minus the camera window's -- clamped to a
minimum of `0`, not left negative: a scene that fits entirely within the
window needs no panning at all on that axis. The Alleyway, for one, is
exactly as wide as the camera window (320 px at scale 4), so it doesn't
pan.
-}
maxDelta : Float -> Float -> Float
maxDelta sceneDimension windowDimension =
    max 0 (sceneDimension - windowDimension)


{-| Parks the camera at `point`, clamped to the scene, and stops following
anyone: DeloresDev's `cameraAt(point)`. Also how a scene change snaps the
camera onto the arriving actor before following her, as TWP's `follow`
does when the actor is in a different scene (`engines/twp/twp.cpp`).
-}
at : Vec2 -> Camera -> Camera
at point camera =
    clampCenter { camera | center = point, mode = WithPosition point }


{-| Start following the given actor id, from wherever the camera is now:
DeloresDev's `cameraFollow(actor)`.
-}
follow : ActorId -> Camera -> Camera
follow actorId camera =
    { camera | mode = Follow actorId }


{-| Moves the camera for this frame.

  - `WithPosition`: it stays at its point.
  - `Follow`: TWP's rule (`Camera::update`, `engines/twp/camera.cpp`), on
    each axis. Once the actor's feet cross a margin of 1/6 of the camera
    around its center, the center moves so they sit exactly on the margin,
    so the camera never lags further behind. Inside the margin it eases
    toward them, by their distance times `followRate` times `dt`
    (seconds) each frame, never past them, so once she stops, the camera
    settles centered on her feet (unless the scene's edge stops it). It
    stops for good once within `settleDistance`, as DeloresDev's does. DeloresDev does the same: on CityHall's upper floor its camera
    sits centered on Delores's feet, at y 154.7 for feet at 154 (measured
    from a DeloresDev screenshot, 2026-10-16).

`actorSize` resolves an actor's own rendered costume size (pixels), needed
for `Actor.absAnchor` -- supplied by the caller (`Main.elm`'s own
`actorSize`) rather than looked up here, so this module doesn't need to
know about costume assets/`PlayingModel` at all.

-}
update : Float -> (Actor -> Vec2) -> { a | actors : Dict ActorId Actor, camera : Camera } -> { a | actors : Dict ActorId Actor, camera : Camera }
update dt actorSize ({ camera, actors } as model) =
    case camera.mode of
        Follow actorId ->
            case Actor.get actorId actors of
                Just actor ->
                    { model | camera = track dt (Actor.absAnchor (actorSize actor) actor) camera }

                Nothing ->
                    -- Do not move camera at all
                    model

        WithPosition _ ->
            model


{-| The center after following `target` (the actor's feet) for one frame
of `dt` seconds -- see `update`.
-}
track : Float -> Vec2 -> Camera -> Camera
track dt target ({ center, width, height } as camera) =
    let
        marginX =
            width / 6

        marginY =
            height / 6

        axis position centerValue margin =
            if position > centerValue + margin then
                position - margin

            else if position < centerValue - margin then
                position + margin

            else
                let
                    distance =
                        position - centerValue

                    step =
                        distance * followRate * dt
                in
                if abs distance < settleDistance then
                    centerValue

                else if distance > 0 then
                    centerValue + min step distance

                else
                    centerValue + max step distance
    in
    clampCenter { camera | center = vec2 (axis target.x center.x marginX) (axis target.y center.y marginY) }


{-| Keeps the center where the whole camera window stays inside the scene:
between half the window and the scene's size minus half the window, on
each axis. A scene no bigger than the window has only one such center.
-}
clampCenter : Camera -> Camera
clampCenter ({ center, width, height, maxDeltaX, maxDeltaY } as camera) =
    { camera
        | center =
            vec2
                (clamp (width / 2) (width / 2 + maxDeltaX) center.x)
                (clamp (height / 2) (height / 2 + maxDeltaY) center.y)
    }


{-| The scene-space point at the camera window's top-left corner. It's
always within `[0, maxDelta]`, since the center is clamped.
-}
translation : Camera -> Vec2
translation { center, width, height } =
    Vec2.sub center (vec2 (width / 2) (height / 2))
