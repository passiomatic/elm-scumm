module Camera exposing
    ( Camera
    , CameraConfig
    , follow
    , init
    )

import AltMath.Vector2 as Vec2 exposing (Vec2, vec2)


type alias Camera =
    Vec2


minDistanceFromEdgeX =
    25


minDistanceFromEdgeY =
    0


{-| Pixels/sec.
-}
cameraSpeed =
    20


init : Vec2 -> Camera
init position =
    position


type alias CameraConfig =
    { viewportWidth : Float
    , viewportHeight : Float
    , maxWidth : Float
    , maxHeight : Float
    }


{-| Start following a given target if it goes beyond a "safe area" screen.
-}
follow : CameraConfig -> Float -> Vec2 -> Camera -> Camera
follow { viewportWidth, viewportHeight, maxWidth, maxHeight } dt target camera =
    let
        newX =
            -- Check if target is moving torwards left/right edges
            if target.x < (camera.x - minDistanceFromEdgeX) then
                target.x

            else if target.x > (camera.x + viewportWidth - minDistanceFromEdgeX) then
                target.x

            else
                camera.x

        newY =
            -- Check if target is moving torwards top/bottom edges
            if target.y > (camera.y + viewportHeight - minDistanceFromEdgeY) then
                target.y

            else if target.y < (camera.y - viewportHeight + minDistanceFromEdgeY) then
                target.y

            else
                camera.y

        t =
            Vec2.sub (vec2 newX newY) camera
                |> Vec2.scale (dt * cameraSpeed)
    in
    -- Move camera to new position along t vector
    Vec2.add camera t
