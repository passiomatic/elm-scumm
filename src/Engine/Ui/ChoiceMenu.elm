module Engine.Ui.ChoiceMenu exposing (view)

{-| The conversation's choices (`Engine.Conversation`), at the bottom left
of the scene, growing upward: DeloresDev's `_addYackChoice`/
`_showYackChoices` (`YackHelpers.dinky:239-291`). Each row starts with a
`●`, in the player's talk color, and turns yellow under the mouse
(`.choice-menu`'s CSS).

Not ported: DeloresDev's wiggle of the row under the mouse
(`imageWiggle`).

-}

import Color exposing (Color)
import Engine.Conversation as Conversation
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events as Events


{-| The `choices`, in `color`. A click on a row sends `choose` its slot,
as its number key does. The menu takes its own clicks, as DOM events,
while the scene ignores them during a conversation.
-}
view : { choose : Int -> msg, color : Color } -> List Conversation.Choice -> Html msg
view config choices =
    H.ul
        [ A.class "choice-menu"
        , A.style "color" (Color.toCssString config.color)
        ]
        (List.map
            (\choice ->
                H.li
                    [ A.class "choice-menu__row"
                    , Events.onClick (config.choose choice.slot)
                    ]
                    [ H.text ("● " ++ choice.text) ]
            )
            choices
        )
