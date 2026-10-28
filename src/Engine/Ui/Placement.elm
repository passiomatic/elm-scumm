module Engine.Ui.Placement exposing (Placement, above, centeredOn)

{-| Where text over the scene goes, kept on screen without measuring it:
the say line (`Engine.Ui.SayLine`) and the hover text
(`Engine.Ui.HoverText`).

TWP and DeloresDev measure the text and shift its center so it stays on
screen (`Talking::say`, `motor.cpp`; `positionHoverText`,
`SystemHelpers.dinky:874-886`). Here the text goes in a box centered on
its point, as wide as the room to the nearer side edge lets it be. The
text's CSS auto margins center it in the box, or, when it doesn't fit,
start it from the box's edge instead: the nearer side edge, which has the
least room. A point off screen is first brought back inside the margins.

-}

import AltMath.Vector2 exposing (Vec2)


{-| A box for text over the scene, in screen pixels. `fromRight` says the
right edge is the nearer one, so text that doesn't fit starts from the
right.
-}
type alias Placement =
    { left : Float
    , top : Float
    , width : Float
    , height : Float
    , fromRight : Bool
    }


{-| From the top margin down to `point`: the text sits on `point`, at
least `margin` inside every edge, as TWP's say line. When it doesn't fit
above `point`, it starts at the top margin instead.
-}
above : { width : Float, height : Float } -> Float -> Vec2 -> Placement
above screen margin point =
    let
        y =
            clamp margin (screen.height - margin) point.y

        { left, width, fromRight } =
            centeredSideways screen margin point.x
    in
    { left = left
    , top = margin
    , width = width
    , height = y - margin
    , fromRight = fromRight
    }


{-| No height, its top on `point`: the text is centered on `point`, at
least `margin` inside the side edges, as DeloresDev's hover text, which
it doesn't move vertically.
-}
centeredOn : { width : Float, height : Float } -> Float -> Vec2 -> Placement
centeredOn screen margin point =
    let
        { left, width, fromRight } =
            centeredSideways screen margin point.x
    in
    { left = left
    , top = point.y
    , width = width
    , height = 0
    , fromRight = fromRight
    }


centeredSideways : { width : Float, height : Float } -> Float -> Float -> { left : Float, width : Float, fromRight : Bool }
centeredSideways screen margin pointX =
    let
        x =
            clamp margin (screen.width - margin) pointX

        roomLeft =
            x - margin

        roomRight =
            screen.width - margin - x

        halfWidth =
            min roomLeft roomRight
    in
    { left = x - halfWidth
    , width = 2 * halfWidth
    , fromRight = roomRight < roomLeft
    }
