module Engine.Ui.VerbMenu exposing (Entry, VerbMenu, open, view)

{-| The right-click verb pop-up: its rows, and how to draw them (`view`).

Which verbs it lists isn't decided here -- that's Zak's `_verbs_for`
(`Shared/VerbHelpers.zak`), asked once when the menu opens, as real
`openVerbsFor` (`VerbHelpers.dinky:300-376`) builds its buttons once.
Choosing a row is Zak's too (`_on_verb_chosen`); `Main.elm` only wires the
two together.

The browser does the rest, as `.verb-menu`'s CSS: it stacks the rows,
highlights the one under the mouse, keeps the menu on screen, and tells
which row was clicked. DeloresDev's menu settings (`Settings.dinky:41-52`)
are in that CSS.

-}

import AltMath.Vector2 exposing (Vec2)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events as Events
import Json.Decode as Decode
import Zak exposing (Value)


{-| One row as Zak reports it: the verb id `_on_verb_chosen` receives, and
its label.
-}
type alias Entry =
    { verb : String
    , label : String
    }


{-| An open pop-up: the object's own Zak table (a scene object's or an
inventory item's), its rows, and where it was right-clicked, in screen
pixels (the space `Mouse.Event.offsetPos` reports).
-}
type alias VerbMenu =
    { target : Value
    , entries : List Entry
    , at : Vec2
    }


{-| The menu for a right click at `at`. `Nothing` for no rows: real
`openVerbsFor` opens nothing when an object has no verbs.
-}
open : Value -> List Entry -> Vec2 -> Maybe VerbMenu
open target entries at =
    if List.isEmpty entries then
        Nothing

    else
        Just { target = target, entries = entries, at = at }


{-| The menu as an HTML overlay: a box of rows below the click, one
button per row. A click on a row sends `choose` its verb, and so does a
right click, as any press on a row runs it. A row keeps its press from
the scene (`ignore`), which would otherwise close the menu before the
click.

The box hangs from an anchor at the click, and the browser shifts it to
stay inside `.verb-menu-layer`, the screen less DeloresDev's margin. The
anchor itself is kept inside the layer, for a click closer to an edge
than the margin.

-}
view : { choose : String -> msg, ignore : msg } -> VerbMenu -> Html msg
view config menu =
    let
        insideLayer value =
            "clamp(0px, " ++ String.fromFloat value ++ "px - var(--verb-menu-margin), 100%)"

        row entry =
            H.button
                [ A.class "verb-menu__row"
                , A.tabindex -1
                , Events.stopPropagationOn "mousedown" (Decode.succeed ( config.ignore, True ))
                , Events.onClick (config.choose entry.verb)
                , Events.custom "contextmenu"
                    (Decode.succeed { message = config.choose entry.verb, stopPropagation = True, preventDefault = True })
                ]
                [ H.text entry.label ]
    in
    H.div [ A.class "verb-menu-layer" ]
        [ H.div
            [ A.class "verb-menu-anchor"
            , A.style "left" (insideLayer menu.at.x)
            , A.style "top" (insideLayer menu.at.y)
            ]
            []
        , H.div [ A.class "verb-menu" ] (List.map row menu.entries)
        ]
