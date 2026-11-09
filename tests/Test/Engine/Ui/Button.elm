module Test.Engine.Ui.Button exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Dict
import Engine.SpriteSheet exposing (SpriteSheet)
import Engine.Ui.Button as Button
import Expect
import Html
import Html.Attributes as A
import Json.Encode as Encode
import Test exposing (Test, describe, test)
import Test.Html.Event as Event
import Test.Html.Query as Query
import Test.Html.Selector as Selector


type Msg
    = Pressed Int


{-| A sheet the size of `GameSheet.png`, with its real `exit_cu` frame
and a made-up `trimmed` one, 10×10 at 3, 2 in a 20×20 canvas.
-}
sheet : SpriteSheet
sheet =
    { image = "GameSheet.png"
    , size = vec2 431 126
    , frames =
        Dict.fromList
            [ ( "exit_cu"
              , { frame = { x = 382, y = 39, width = 24, height = 25 }
                , offset = vec2 0 0
                , sourceSize = vec2 25 25
                }
              )
            , ( "trimmed"
              , { frame = { x = 0, y = 0, width = 10, height = 10 }
                , offset = vec2 3 2
                , sourceSize = vec2 20 20
                }
              )
            ]
    }


{-| The frame named `frame` as a button at 60, 60, scaled by 3, with the
close-ups' back button's tints and wiggle.
-}
button : String -> Query.Single Msg
button frame =
    Button.art "delores/SpriteSheets/GameSheet.png" sheet frame
        |> Maybe.map
            (\art ->
                Button.view
                    { art = art
                    , center = vec2 60 60
                    , scale = 3
                    , color = "#e492ff"
                    , hoverColor = "#db6cff"
                    , wiggle = 2
                    , press = Pressed
                    }
            )
        |> Maybe.withDefault (Html.text "")
        |> Query.fromHtml


{-| Its whole `style` attribute, for a box at `left`, `top`, sized `size`,
showing the sheet from `position`.
-}
style : String -> String -> String -> String -> String
style left top size position =
    [ "left: " ++ left ++ ";"
    , "top: " ++ top ++ ";"
    , size
    , "background-image: url(\"delores/SpriteSheets/GameSheet.png\");"
    , "background-position: " ++ position ++ ";"
    , "background-size: 1293px 378px;"
    , "mask-image: url(\"delores/SpriteSheets/GameSheet.png\");"
    , "mask-position: " ++ position ++ ";"
    , "mask-size: 1293px 378px;"
    , "--color: #e492ff;"
    , "--hover-color: #db6cff;"
    , "--wiggle: 2;"
    ]
        |> String.join " "


suite : Test
suite =
    describe "Engine.Ui.Button"
        [ test "a frame the sheet doesn't have makes no art" <|
            \_ ->
                Button.art "GameSheet.png" sheet "nothing"
                    |> Expect.equal Nothing
        , test "the back button's box, as measured live: the frame scaled by 3, its canvas centered at 60, 60, the whole sheet scaled behind it" <|
            \_ ->
                button "exit_cu"
                    |> Query.has
                        [ Selector.class "ui-button"
                        , Selector.attribute (A.attribute "style" (style "22.5px" "22.5px" "width: 72px; height: 75px;" "-1146px -117px"))
                        ]
        , test "a trimmed frame sits at its offset in its canvas" <|
            \_ ->
                button "trimmed"
                    |> Query.has
                        [ Selector.attribute (A.attribute "style" (style "39px" "36px" "width: 30px; height: 30px;" "0px 0px"))
                        ]
        , test "a press sends its mouse button" <|
            \_ ->
                button "exit_cu"
                    |> Event.simulate (Event.custom "mousedown" (Encode.object [ ( "button", Encode.int 0 ) ]))
                    |> Event.expect (Pressed 0)
        , test "its context menu is a right press, kept from the scene" <|
            \_ ->
                button "exit_cu"
                    |> Event.simulate (Event.custom "contextmenu" (Encode.object []))
                    |> Event.expect (Pressed 2)
        ]
