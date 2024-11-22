module Viewport exposing
    ( Viewport
    , init
    , setFollowMode
    , toTransform
    , translation
    , update
    )

{-| The viewport represents a "window" into a room and allows to scroll within it.
-}

import Actor
import AltMath.Vector2 as Vec2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Canvas.Settings.Advanced as Advanced exposing (Transform)
import Dict exposing (Dict)
import Game exposing (Actor, ActorId)


type alias Viewport =
    { width : Float
    , height : Float
    , maxDeltaX : Float
    , maxDeltaY : Float
    , offset : Vec2
    , mode : Mode
    }


type Mode
    = Follow ActorId
    | WithPosition Vec2


minDistanceFromEdgeX =
    60


minDistanceFromEdgeY =
    10


{-| Pixels/sec.
-}
cameraSpeed =
    90


{-| Setup a fixed viewport pointing it to 0;0, the canvas top left corner.
-}
init : Float -> Float -> Float -> Float -> Viewport
init width height maxWidth maxHeight =
    { width = width
    , height = height
    , maxDeltaX = maxWidth - width
    , maxDeltaY = maxHeight - height
    , offset = Vector2.zero
    , mode = WithPosition Vector2.zero
    }


{-| Start following the given actor id.
-}
setFollowMode : ActorId -> Viewport -> Viewport
setFollowMode actorId viewport =
    { viewport | mode = Follow actorId }


update : Float -> { a | actors : Dict ActorId Actor, viewport : Viewport } -> { a | actors : Dict ActorId Actor, viewport : Viewport }
update dt ({ viewport, actors } as model) =
    case viewport.mode of
        Follow actorId ->
            case Actor.get actorId actors of
                Just actor ->
                    { model | viewport = follow dt (Actor.absPivot actor) viewport }

                Nothing ->
                    -- Do not move camera at all
                    model

        WithPosition position ->
            -- @@TODO
            model


{-| Start following a given target position if it is beyond a "safe area" screen.
-}
follow : Float -> Vec2 -> Viewport -> Viewport
follow dt target ({ offset, width, height } as viewport) =
    let
        deltaX =
            -- Check if target is moving torwards left/right edges
            if target.x < (offset.x + minDistanceFromEdgeX) then
                target.x - (offset.x + minDistanceFromEdgeX)

            else if target.x > (offset.x + width - minDistanceFromEdgeX) then
                target.x - (offset.x + width - minDistanceFromEdgeX)

            else
                0

        deltaY =
            -- Check if target is moving torwards top/bottom edges
            -- if target.y < (offset.y + minDistanceFromEdgeY) then
            --     target.y - (offset.y + minDistanceFromEdgeX)
            -- else if target.y > (offset.y + height - minDistanceFromEdgeY) then
            --     target.y - (offset.y + height - minDistanceFromEdgeX)
            -- else
            0
    in
    if deltaX == 0 && deltaY == 0 then
        -- No movement since previous frame
        viewport

    else
        let
            newOffset =
                vec2 deltaX deltaY
                    -- |> Debug.log "delta"
                    |> Vec2.scale (dt * cameraSpeed)
                    -- |> Debug.log "scaled delta"
                    |> Vec2.add offset
        in
        { viewport | offset = newOffset }


translation : Viewport -> Vec2
translation { maxDeltaX, maxDeltaY, offset } =
    let
        -- Do not traslate beyond bounds
        tx =
            min maxDeltaX (max 0 offset.x)

        ty =
            min maxDeltaY (max 0 offset.y)
    in
    --Debug.log "t" (vec2 tx ty)
    vec2 tx ty


toTransform : Viewport -> Transform
toTransform viewport =
    let
        t =
            translation viewport
    in
    Advanced.translate -t.x -t.y
