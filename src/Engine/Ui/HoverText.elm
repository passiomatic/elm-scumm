module Engine.Ui.HoverText exposing (HoverText, view)

{-| The text that follows the mouse over an object, an actor or an
inventory item ("Talk to Sandy"), DeloresDev's hover text
(`createHoverText`/`positionHoverText`/`_hoverObject`,
`SystemHelpers.dinky:826-946`).

The text itself is Zak's (`_create_hover_name`); this is only where it
goes: centered on the mouse, a little above it. In screen pixels, like
`Engine.Ui.VerbMenu`.

Not ported yet: DeloresDev shifts the text horizontally to keep it on
screen, which needs its width.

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


{-| Keyed by `target`, so a newly hovered object gets a new element, and
`.hover-text`'s CSS animation (DeloresDev's `imageQuickPop`) plays again,
as DeloresDev pops the text each time it's created. Moving over the same
object keeps the element, so it doesn't.
-}
view : HoverText -> Html msg
view { text, position, target } =
    Html.Keyed.node "div"
        [ A.style "display" "contents" ]
        [ ( target
          , H.div
                [ A.class "hover-text"
                , A.style "left" (String.fromFloat position.x ++ "px")
                , A.style "top" (String.fromFloat (position.y - offset) ++ "px")
                ]
                [ H.text text ]
          )
        ]
