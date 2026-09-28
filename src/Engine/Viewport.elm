module Engine.Viewport exposing
    ( Viewport
    , init
    , resize
    , setFollowMode
    , translation
    , update
    )

{-| The viewport represents a "window" into a scene and allows to scroll within it.
-}

import Engine.Actor as Actor
import AltMath.Vector2 as Vec2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Dict exposing (Dict)
import Engine exposing (Actor, ActorId)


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
    , maxDeltaX = maxDelta maxWidth width
    , maxDeltaY = maxDelta maxHeight height
    , offset = Vector2.zero
    , mode = WithPosition Vector2.zero
    }


{-| Updates the viewport's own window size (`width`/`height`, and the
`maxDeltaX`/`maxDeltaY` pan bounds derived from it against the room's
unchanged `maxWidth`/`maxHeight`) without resetting `offset`/`mode` --
unlike `init`, which is for actually entering a room. Needed now that the
window (and so the visible camera window) can resize while a room stays
current -- see `Main.elm`'s `WindowResized` handling.
-}
resize : Float -> Float -> Float -> Float -> Viewport -> Viewport
resize width height maxWidth maxHeight viewport =
    { viewport
        | width = width
        , height = height
        , maxDeltaX = maxDelta maxWidth width
        , maxDeltaY = maxDelta maxHeight height
    }


{-| The room's own dimension minus the camera window's -- clamped to a
minimum of `0`, not left negative: a room that fits entirely within the
window (the room-space dimension is *smaller* than the window's own)
needs *no* panning at all on that axis, not a constant negative
translation `translation`'s own clamping would otherwise produce (`min
maxDelta (max 0 offset.x)` picks `maxDelta` itself whenever it's the
smaller, negative number). This matters a lot more now that the window
width driving the camera can genuinely exceed a narrow room's own width
(a wide enough browser window), not just a theoretical edge case.
-}
maxDelta : Float -> Float -> Float
maxDelta roomDimension windowDimension =
    max 0 (roomDimension - windowDimension)


{-| Start following the given actor id.
-}
setFollowMode : ActorId -> Viewport -> Viewport
setFollowMode actorId viewport =
    { viewport | mode = Follow actorId }


{-| `actorSize` resolves an actor's own rendered costume size (pixels),
needed for `Actor.absAnchor` -- supplied by the caller (`Main.elm`'s own
`actorSize`) rather than looked up here, so this module doesn't need to
know about costume assets/`PlayingModel` at all.
-}
update : Float -> (Actor -> Vec2) -> { a | actors : Dict ActorId Actor, viewport : Viewport } -> { a | actors : Dict ActorId Actor, viewport : Viewport }
update dt actorSize ({ viewport, actors } as model) =
    case viewport.mode of
        Follow actorId ->
            case Actor.get actorId actors of
                Just actor ->
                    { model | viewport = follow dt (Actor.absAnchor (actorSize actor) actor) viewport }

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
            -- Check if target is moving towards top/bottom edges -- same
            -- shape as `deltaX` above, `width`/`minDistanceFromEdgeX`
            -- swapped for `height`/`minDistanceFromEdgeY`. (This was
            -- previously commented out with `minDistanceFromEdgeX` still
            -- used in both return expressions below -- a copy/paste bug
            -- that would have moved the camera vertically by the
            -- *horizontal* dead-zone width, fixed here alongside
            -- uncommenting.)
            if target.y < (offset.y + minDistanceFromEdgeY) then
                target.y - (offset.y + minDistanceFromEdgeY)

            else if target.y > (offset.y + height - minDistanceFromEdgeY) then
                target.y - (offset.y + height - minDistanceFromEdgeY)

            else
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
    vec2 tx ty
