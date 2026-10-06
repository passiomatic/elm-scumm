module Test.Engine.Ui.VerbMenu exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Engine.Ui.VerbMenu as VerbMenu
import Expect
import Test exposing (Test, describe, test)
import Zak exposing (Value(..))


entries : List VerbMenu.Entry
entries =
    [ { verb = "verb_look_at", label = "Look at" }
    , { verb = "verb_pick_up", label = "Pick up" }
    ]


open : Float -> Float -> Maybe VerbMenu.VerbMenu
open x y =
    VerbMenu.open 1280 720 (String "target") entries (vec2 x y)


centers : Maybe VerbMenu.VerbMenu -> List ( Float, Float )
centers menu =
    menu
        |> Maybe.map (.rows >> List.map (\row -> ( row.center.x, row.center.y )))
        |> Maybe.withDefault []


suite : Test
suite =
    describe "Engine.Ui.VerbMenu"
        [ test "no rows opens nothing" <|
            \_ ->
                VerbMenu.open 1280 720 (String "target") [] (vec2 600 300)
                    |> Expect.equal Nothing
        , test "the first row sits 25 px below the click, one row every 33 px" <|
            \_ ->
                centers (open 600 300)
                    |> Expect.equal [ ( 600, 325 ), ( 600, 358 ) ]
        , test "near the bottom-right corner the whole menu is moved back 10 px inside the screen" <|
            \_ ->
                -- 200 px wide, 2 * 33 px tall.
                centers (open 1275 715)
                    |> Expect.equal [ ( 1170, 660.5 ), ( 1170, 693.5 ) ]
        , test "near the left edge too" <|
            \_ ->
                centers (open 5 300)
                    |> List.map Tuple.first
                    |> Expect.equal [ 110, 110 ]
        , test "hitTest finds the row under the point, across the menu's full width" <|
            \_ ->
                open 600 300
                    |> Maybe.andThen (VerbMenu.hitTest (vec2 690 360))
                    |> Maybe.map .verb
                    |> Expect.equal (Just "verb_pick_up")
        , test "hitTest outside the menu finds nothing" <|
            \_ ->
                open 600 300
                    |> Maybe.andThen (VerbMenu.hitTest (vec2 600 200))
                    |> Expect.equal Nothing
        ]
