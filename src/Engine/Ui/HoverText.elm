module Engine.Ui.HoverText exposing (HoverText, Placement, placement, view)

{-| The text that follows the mouse over an object, an actor or an
inventory item ("Talk to Sandy"), DeloresDev's hover text
(`createHoverText`/`positionHoverText`/`_hoverObject`,
`SystemHelpers.dinky:826-946`).

The text itself is Zak's (`_create_hover_name`); this is only where it
goes: centered on the mouse, a little above it, and shifted horizontally
to stay on screen (`placement`). In screen pixels, like
`Engine.Ui.VerbMenu`.

-}

import AltMath.Vector2 exposing (Vec2)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Keyed


{-| The text, the mouse position it follows, and which object it's about
(`target`: any string unique to the hovered object).
-}
type alias HoverText =
    { text : String
    , position : Vec2
    , target : String
    }


{-| DeloresDev's `hover_offset`, `point(0, 20)`: how far above the mouse
the text's center sits (its y points up; ours points down).
-}
offset : Float
offset =
    20


{-| How close to the screen's side edges the text can get, in screen
pixels: the width of `.hover-text__text`'s outline. DeloresDev keeps the
whole text image on screen, outline included, but our outline is a
`text-shadow`, which the text's width leaves out.
-}
margin : Float
margin =
    4


{-| The text's box (`placement`), in screen pixels. It has no height: the
text is centered on its top.
-}
type alias Placement =
    { left : Float
    , top : Float
    , width : Float
    , fromRight : Bool
    }


{-| The box the text goes in, for the mouse position, on a screen
`screenWidth` wide.

DeloresDev measures the text and shifts its center so it stays on screen
(`positionHoverText`, `SystemHelpers.dinky:874-886`). This needs no
measuring, as `Engine.Ui.SayLine.placement`: the box is centered on the
mouse, as wide as the nearer side edge lets it be. `.hover-text`'s CSS
centers the text in it, or, when it doesn't fit, starts it from the box's
edge instead, the nearer side edge (`fromRight`). Vertically DeloresDev
doesn't shift the text, so neither does this.

-}
placement : Float -> Vec2 -> Placement
placement screenWidth position =
    let
        x =
            clamp margin (screenWidth - margin) position.x

        roomLeft =
            x - margin

        roomRight =
            screenWidth - margin - x

        halfWidth =
            min roomLeft roomRight
    in
    { left = x - halfWidth
    , top = position.y - offset
    , width = 2 * halfWidth
    , fromRight = roomRight < roomLeft
    }


{-| The text, on a screen `screenWidth` wide.

Keyed by `target`, so a newly hovered object gets a new element, and
`.hover-text__text`'s CSS animation (DeloresDev's `imageQuickPop`) plays
again, as DeloresDev pops the text each time it's created. Moving over the
same object keeps the element, so it doesn't.

-}
view : Float -> HoverText -> Html msg
view screenWidth { text, position, target } =
    let
        box =
            placement screenWidth position
    in
    Html.Keyed.node "div"
        [ A.style "display" "contents" ]
        [ ( target
          , H.div
                [ A.class "hover-text"
                , A.classList [ ( "hover-text--from-right", box.fromRight ) ]
                , A.style "left" (px box.left)
                , A.style "top" (px box.top)
                , A.style "width" (px box.width)
                ]
                [ H.div [ A.class "hover-text__text" ] [ H.text text ] ]
          )
        ]


px : Float -> String
px value =
    String.fromFloat value ++ "px"
