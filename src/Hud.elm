module Hud exposing (init, nextItemPosition, view)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Engine.Geometry as Geometry exposing (Rect)
import Html as H exposing (Html)
import Html.Attributes as A


iconSize =
    20


padding =
    3


margin =
    4


gap =
    3


init : Float -> Float -> Rect
init width height =
    Rect margin (height - margin - padding * 2 - iconSize) (width - margin * 2) (padding * 2 + iconSize)


{-| The hover text (DeloresDev's "cursor sentence", built in Zak by
`_create_hover_name` -- see `Main.createHoverText`), as a plain
screen-fixed `Html` overlay -- moved
off `Canvas.text` alongside this codebase's own `Canvas` removal. Inventory
items (the icon row `Engine.inventory actors` would supply) and the HUD's
own background bar are still deliberately not rendered -- not needed for
now; `hud`'s own geometry is still used for hit-testing (`Main.elm`'s
`MouseMoved`/`MouseClicked`), independent of what's drawn here.

`scaling` is the current room's own pixels-per-unit factor (`Main.elm`'s
`sceneScalingFor`) -- the HUD text doesn't move with the camera (unlike
room content), so unlike `Engine.Actor.renderBalloon`'s screen-position
math, no viewport-translation subtraction is needed here, only scaling.
Styled via the `.sentence` CSS class (`Misc/app.css`) for
font/size/color, matching `.balloon`'s own
class-driven-styling precedent rather than duplicating those as inline
styles.
-}
view : Float -> { a | hud : Rect, hoverText : String } -> Html msg
view scaling { hud, hoverText } =
    let
        position =
            vec2 (margin + hud.width / 2) (hud.y - 3)
                |> Vector2.scale scaling
    in
    H.div
        [ A.class "sentence"
        , A.style "position" "absolute"
        , A.style "left" (String.fromFloat position.x ++ "px")
        , A.style "top" (String.fromFloat position.y ++ "px")
        , A.style "transform" "translate(-50%, -25%)"
        , A.style "white-space" "nowrap"
        ]
        [ H.text hoverText ]


nextItemPosition : Rect -> Int -> Vec2
nextItemPosition rect count =
    let
        x =
            rect.x + padding + toFloat count * (iconSize + gap)

        y =
            rect.y + padding
    in
    vec2 x y
