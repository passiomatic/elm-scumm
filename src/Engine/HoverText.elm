module Engine.HoverText exposing (HoverText, view)

{-| The text that follows the mouse over an object, an actor or an
inventory item ("Talk to Sandy"), DeloresDev's hover text
(`createHoverText`/`positionHoverText`/`_hoverObject`,
`SystemHelpers.dinky:826-946`).

The text itself is Zak's (`_create_hover_name`); this is only where it
goes: centered on the mouse, a little above it. In screen pixels, like
`Engine.VerbMenu`.

Not ported yet: DeloresDev shifts the text horizontally to keep it on
screen, which needs its width.

-}

import AltMath.Vector2 exposing (Vec2)
import Html as H exposing (Html)
import Html.Attributes as A


{-| The text, and the mouse position it follows.
-}
type alias HoverText =
    { text : String
    , position : Vec2
    }


{-| DeloresDev's `hover_offset`, `point(0, 20)`: how far above the mouse
the text's center sits (its y points up; ours points down).
-}
offset : Float
offset =
    20


view : HoverText -> Html msg
view { text, position } =
    H.div
        [ A.class "hover-text"
        , A.style "left" (String.fromFloat position.x ++ "px")
        , A.style "top" (String.fromFloat (position.y - offset) ++ "px")
        ]
        [ H.text text ]
