module Camera exposing
    ( Camera
    , follow
    , init
    )

import AltMath.Vector2 as Vec2 exposing (Vec2, vec2)


type alias Camera =
    Vec2


minDistanceFromEdgeX =
    50

minDistanceFromEdgeY =
    0

{-| Pixels/sec.
-}
cameraSpeed =
    100


init : Vec2 -> Camera
init position =
    position


{-| Start following a given target if it goes beyond a "safe area" centered on screen.
-}
follow : { a | viewWidth : Float, viewHeight : Float, viewScale : Float } -> Float -> Vec2 -> Camera -> Camera
follow { viewWidth, viewHeight, viewScale } dt target camera =
    let
        newX =
            -- Check if target is moving torwards left/right edges
            if target.x < (camera.x - viewWidth * 0.5 / viewScale + minDistanceFromEdgeX) then
                target.x

            else if target.x > (camera.x + viewWidth * 0.5 / viewScale - minDistanceFromEdgeX) then
                target.x

            else
                camera.x

        newY =
            -- Check if target is moving torwards top/bottom edges
            if target.y > (camera.y + viewHeight * 0.5 / viewScale - minDistanceFromEdgeY) then
                target.y

            else if target.y < (camera.y - viewHeight * 0.5 / viewScale + minDistanceFromEdgeY) then
                target.y

            else
                camera.y

        t =
            Vec2.sub (vec2 newX newY) camera
                |> Vec2.scale (dt * cameraSpeed)
    in
    -- Move camera to new position along t vector
    Vec2.add camera t