module Test.Engine.Ui.VerbMenu exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Engine.Ui.VerbMenu as VerbMenu
import Expect
import Html
import Json.Encode as Encode
import Test exposing (Test, describe, test)
import Test.Html.Event as Event
import Test.Html.Query as Query
import Test.Html.Selector as Selector
import Zak exposing (Value(..))


type Msg
    = Chosen String
    | Ignored


entries : List VerbMenu.Entry
entries =
    [ { verb = "verb_look_at", label = "Look at" }
    , { verb = "verb_pick_up", label = "Pick up" }
    ]


{-| The "Pick up" row of a menu opened at 600, 300.
-}
pickUpRow : Query.Single Msg
pickUpRow =
    VerbMenu.open (String "target") entries (vec2 600 300)
        |> Maybe.map (VerbMenu.view { choose = Chosen, ignore = Ignored })
        |> Maybe.withDefault (Html.text "")
        |> Query.fromHtml
        |> Query.find [ Selector.class "verb-menu__row", Selector.containing [ Selector.text "Pick up" ] ]


suite : Test
suite =
    describe "Engine.Ui.VerbMenu"
        [ test "no rows opens nothing" <|
            \_ ->
                VerbMenu.open (String "target") [] (vec2 600 300)
                    |> Expect.equal Nothing
        , test "one button per row, in order" <|
            \_ ->
                VerbMenu.open (String "target") entries (vec2 600 300)
                    |> Maybe.map (VerbMenu.view { choose = Chosen, ignore = Ignored })
                    |> Maybe.withDefault (Html.text "")
                    |> Query.fromHtml
                    |> Query.findAll [ Selector.tag "button" ]
                    |> Query.count (Expect.equal 2)
        , test "a click on a row chooses its verb" <|
            \_ ->
                pickUpRow
                    |> Event.simulate Event.click
                    |> Event.expect (Chosen "verb_pick_up")
        , test "a right click on a row chooses its verb too" <|
            \_ ->
                pickUpRow
                    |> Event.simulate (Event.custom "contextmenu" (Encode.object []))
                    |> Event.expect (Chosen "verb_pick_up")
        , test "a press on a row is kept from the scene" <|
            \_ ->
                pickUpRow
                    |> Event.simulate Event.mouseDown
                    |> Event.expect Ignored
        ]
