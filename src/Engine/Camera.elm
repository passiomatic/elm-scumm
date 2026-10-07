module Engine.Camera exposing
    ( Camera
    , at
    , follow
    , init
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
  - `Follow`: TWP's rule (`Camera::update`, `engines/twp/camera.cpp`). The
    actor's feet may move within a margin of 1/6 of the camera around its
    center; once they cross it, the center moves so they sit exactly on the
    margin. So the camera keeps up without lagging behind, and where it
    comes to rest doesn't depend on frame timing.

`actorSize` resolves an actor's own rendered costume size (pixels), needed
for `Actor.absAnchor` -- supplied by the caller (`Main.elm`'s own
`actorSize`) rather than looked up here, so this module doesn't need to
know about costume assets/`PlayingModel` at all.

-}
update : (Actor -> Vec2) -> { a | actors : Dict ActorId Actor, camera : Camera } -> { a | actors : Dict ActorId Actor, camera : Camera }
update actorSize ({ camera, actors } as model) =
    case camera.mode of
        Follow actorId ->
            case Actor.get actorId actors of
                Just actor ->
                    { model | camera = track (Actor.absAnchor (actorSize actor) actor) camera }

                Nothing ->
                    -- Do not move camera at all
                    model

        WithPosition _ ->
            model


{-| The center after following `target` (the actor's feet) for one frame --
see `update`.
-}
track : Vec2 -> Camera -> Camera
track target ({ center, width, height } as camera) =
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
                centerValue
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
