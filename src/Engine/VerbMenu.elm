module Engine.VerbMenu exposing (Entry, Row, VerbMenu, hitTest, hover, open, view)

{-| The right-click verb pop-up: where its rows go (`open`), which one is
under the mouse (`hitTest`), and how to draw it (`view`).

Which verbs it lists isn't decided here -- that's Zak's `_verbs_for`
(`Game/SystemHelpers.zak`), asked once when the menu opens, as real
`openVerbsFor` (`VerbHelpers.dinky:300-376`) builds its buttons once.
Choosing a row is Zak's too (`_on_verb_chosen`); `Main.elm` only wires the
two together.

Everything here is in **screen pixels** (the scene wrapper's own physical
pixels, the space `Mouse.Event.offsetPos` reports), like
`Engine.Inventory`. The physical canvas is 1280 × 720, DeloresDev's own UI
space, so its menu settings (`Settings.dinky:41-52`) apply as they are.

The rows are HTML text, which Elm can't measure, so every row is hit-tested
across one fixed `width` rather than its own label's width.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Engine.Geometry as Geometry exposing (Rect)
import Html as H exposing (Html)
import Html.Attributes as A
import Zak.Internal.Runtime exposing (Value)


{-| One row as Zak reports it: the verb id `_on_verb_chosen` receives, and
its label.
-}
type alias Entry =
    { verb : String
    , label : String
    }


{-| One laid-out row: `center` in screen pixels.
-}
type alias Row =
    { verb : String
    , label : String
    , center : Vec2
    }


{-| An open pop-up: the object's own Zak table (a room object's or an
inventory item's), its rows, and the verb under the mouse, if any.
-}
type alias VerbMenu =
    { target : Value
    , rows : List Row
    , hovered : Maybe String
    }


{-| `SETTING(verbmenu_spacing)`: the distance between two rows.
-}
spacing : Float
spacing =
    33


{-| `SETTING(verbmenu_offset)`: the first row sits this far below the
click.
-}
offset : Float
offset =
    25


{-| `SETTING(verb_menu_margin)`: the closest the menu gets to a screen
edge.
-}
margin : Float
margin =
    10


{-| Every row's hit-test (and backing) width -- wide enough for the
longest single-noun label ("Push right") in the `.hover-text` font.
-}
width : Float
width =
    200


{-| Lays the menu out for a right click at `clickPoint`: the first row
`offset` below the click, one row every `spacing` downward, the whole
menu then moved back inside the screen, `margin` from every edge (real
`openVerbsFor`'s own clamping). `Nothing` for no rows: real `openVerbsFor`
opens nothing when an object has no verbs.

One deliberate fix: the real clamp treats the first row as the menu's
center, so a long menu can still run off the bottom; this clamps the
rows' own box.
-}
open : Float -> Float -> Value -> List Entry -> Vec2 -> Maybe VerbMenu
open screenWidth screenHeight target entries clickPoint =
    if List.isEmpty entries then
        Nothing

    else
        let
            height =
                toFloat (List.length entries) * spacing

            left =
                (clickPoint.x - width / 2)
                    |> clamp margin (screenWidth - margin - width)

            top =
                (clickPoint.y + offset - spacing / 2)
                    |> clamp margin (screenHeight - margin - height)

            row index entry =
                { verb = entry.verb
                , label = entry.label
                , center = vec2 (left + width / 2) (top + spacing / 2 + toFloat index * spacing)
                }
        in
        Just { target = target, rows = List.indexedMap row entries, hovered = Nothing }


{-| The row under `point` (screen pixels), if any.
-}
hitTest : Vec2 -> VerbMenu -> Maybe Row
hitTest point menu =
    menu.rows
        |> List.filter (\row -> Geometry.isPointInside point (rowRect row))
        |> List.head


{-| Records the row under `point`, drawn highlighted.
-}
hover : Vec2 -> VerbMenu -> VerbMenu
hover point menu =
    { menu | hovered = hitTest point menu |> Maybe.map .verb }


rowRect : Row -> Rect
rowRect row =
    Rect (row.center.x - width / 2) (row.center.y - spacing / 2) width spacing


{-| The menu as an HTML overlay: a 75% black backing (real `openVerbsFor`'s
`verb_backing`) and one centered label per row, the hovered one yellow
(its `BUTTON_EVENT_ENTER` color). `pointer-events: none` throughout, so
the scene wrapper keeps receiving every mouse event with the same
`offsetPos` -- `hitTest` does the rest.
-}
view : VerbMenu -> Html msg
view menu =
    case ( List.head menu.rows, List.head (List.reverse menu.rows) ) of
        ( Just first, Just last ) ->
            let
                top =
                    first.center.y - spacing / 2

                height =
                    last.center.y + spacing / 2 - top

                px value =
                    String.fromFloat value ++ "px"

                viewRow row =
                    H.div
                        [ A.class "verb-menu__row"
                        , A.classList [ ( "verb-menu__row--hovered", menu.hovered == Just row.verb ) ]
                        , A.style "top" (px (row.center.y - spacing / 2 - top))
                        , A.style "height" (px spacing)
                        , A.style "line-height" (px spacing)
                        ]
                        [ H.text row.label ]
            in
            H.div
                [ A.class "verb-menu"
                , A.style "left" (px (first.center.x - width / 2))
                , A.style "top" (px top)
                , A.style "width" (px width)
                , A.style "height" (px height)
                ]
                (List.map viewRow menu.rows)

        _ ->
            H.text ""
