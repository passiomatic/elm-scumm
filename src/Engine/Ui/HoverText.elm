module Engine.Ui.HoverText exposing (HoverText, view)

{-| The text that follows the mouse over an object, an actor or an
inventory item ("Talk to Sandy"), DeloresDev's hover text
(`createHoverText`/`positionHoverText`/`_hoverObject`,
`SystemHelpers.dinky:826-946`).

The text itself is the game's (`Input.on_hover`); this is only where it
goes: centered on the mouse, a little above it, and shifted horizontally
to stay on screen (`Engine.Ui.Placement.centeredOn`). In screen pixels,
like `Engine.Ui.VerbMenu`.

-}

import AltMath.Vector2 exposing (Vec2, vec2)
import Engine.Ui.Placement as Placement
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


{-| The text, on `screen`. `.hover-text`'s CSS centers the text on the top
of its box (`Placement.centeredOn`).

Keyed by `target`, so a newly hovered object gets a new element, and
`.hover-text__text`'s CSS animation (DeloresDev's `imageQuickPop`) plays
again, as DeloresDev pops the text each time it's created. Moving over the
same object keeps the element, so it doesn't.

-}
view : { width : Float, height : Float } -> HoverText -> Html msg
view screen { text, position, target } =
    let
        box =
            Placement.centeredOn screen margin (vec2 position.x (position.y - offset))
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
