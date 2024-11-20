module Camera exposing
    ( Camera
    , CameraConfig
    , follow
    , init, translation
    )

import AltMath.Vector2 as Vec2 exposing (Vec2, vec2)



-- import Canvas.Settings.Advanced as Advanced


type alias Camera =
    Vec2



-- type Camera_ =
--     Following ActorId Vec2
--     | WithPosition Vec2


minDistanceFromEdgeX =
    25


minDistanceFromEdgeY =
    10


{-| Pixels/sec.
-}
cameraSpeed =
    15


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
        -- maxDeltaX = maxWidth - viewportWidth
        newX =
            -- Check if target is moving torwards left/right edges
            if target.x < (camera.x + minDistanceFromEdgeX) then
                target.x

            else if target.x > (camera.x + viewportWidth - minDistanceFromEdgeX) then
                target.x

            else
                camera.x

        newY =
            -- Check if target is moving torwards bottom/top edges
            if target.y > (camera.y + viewportHeight - minDistanceFromEdgeY) then
                target.y

            else if target.y < (camera.y + minDistanceFromEdgeY) then
                target.y

            else
                camera.y

        t =
            Vec2.sub (vec2 newX newY) camera
                |> Vec2.scale (dt * cameraSpeed)
    in
    -- Move camera to new position along t vector
    Vec2.add camera t


translation : CameraConfig -> Camera -> Vec2
translation { viewportWidth, viewportHeight, maxWidth, maxHeight } camera =
    let
        tx =
            min (maxWidth - viewportWidth) (max 0 (camera.x - viewportWidth))

        ty =
            0
    in
    vec2 -tx ty
