module Engine.Ui.YackMenu exposing (choices, choose, view)

{-| A conversation's menu of choices: DeloresDev's `_showYackChoices`
and `_addYackChoice` (`YackHelpers.dinky:239-291`). It sits at the bottom
left of the scene and grows upward, one line per choice in the selected
actor's talk color; the line under the mouse turns yellow, and a click,
or the choice's number key, picks it.

The conversation's runner (`Game/YackHelpers.zak`) keeps the texts it's
showing in the Zak global `_yack_choices`, empty when there's no menu,
and waits for `_yack_chosen`: the picked one's number, counting from 1
(DeloresDev's `yackChoice(index)`).

-}

import Color exposing (Color)
import Engine
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events as E
import Zak exposing (Value(..), World)


{-| The texts of the menu's choices, in order: none when there's no menu,
nor when no conversation is running (`Engine.isYacking`), as when its
runner failed with the menu up.
-}
choices : World -> List String
choices world =
    (if Engine.isYacking world then
        Zak.getGlobal "_yack_choices" world

     else
        Nothing
    )
        |> Maybe.andThen (\value -> Zak.items value world)
        |> Maybe.withDefault []
        |> List.filterMap
            (\value ->
                case value of
                    String text ->
                        Just text

                    _ ->
                        Nothing
            )


{-| Picks the choice with this number, counting from 1; a number with no
choice does nothing.
-}
choose : Int -> World -> World
choose number world =
    if number >= 1 && number <= List.length (choices world) then
        Zak.setGlobal "_yack_chosen" (Number (toFloat number)) world

    else
        world


{-| The menu, with each line in `color`; `onChoose` gets the number of
the one clicked.
-}
view : (Int -> msg) -> Color -> List String -> List (Html msg)
view onChoose color texts =
    if List.isEmpty texts then
        []

    else
        [ H.div [ A.class "yack-menu", A.style "--talk-color" (Color.toCssString color) ]
            (List.indexedMap
                (\index text ->
                    H.div [ A.class "yack-menu__choice", E.onClick (onChoose (index + 1)) ] [ H.text ("● " ++ text) ]
                )
                texts
            )
        ]
