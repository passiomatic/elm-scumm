module Test.Engine.Ui.SceneText exposing (suite)

import AltMath.Vector2 exposing (vec2)
import Color
import Engine.SceneText as SceneText exposing (SceneText)
import Engine.Ui.SceneText
import Expect
import Html
import Test exposing (Test, describe, test)
import Test.Html.Query as Query
import Test.Html.Selector as Selector


{-| The Note's text, as `Scene.draw_text` keeps it: DeloresDev's numbers
in a 640x360 scene.
-}
note : SceneText
note =
    { at = vec2 145 70
    , pieces = [ { text = "Story.\n", color = Nothing }, { text = "Photo. ✓", color = Just (Color.rgb255 0 128 0) } ]
    , font = "Savior1"
    , size = 24
    , color = Color.black
    , align = SceneText.Left
    , width = Just 400
    , rotation = -3.5
    }


{-| `texts` at scale 2, under a camera at the origin, `cover` covered.
-}
render : Float -> List SceneText -> Query.Single msg
render cover texts =
    Engine.Ui.SceneText.view 2 (vec2 0 0) cover texts
        |> Html.div []
        |> Query.fromHtml


suite : Test
suite =
    describe "Engine.Ui.SceneText"
        [ test "one element per text" <|
            \_ ->
                render 0 [ note, { note | at = vec2 335 70 } ]
                    |> Query.findAll [ Selector.class "scene-text" ]
                    |> Query.count (Expect.equal 2)
        , test "the look in screen pixels, inline, turned about its top left corner" <|
            \_ ->
                render 0 [ note ]
                    |> Query.find [ Selector.class "scene-text" ]
                    |> Query.has
                        [ Selector.style "left" "290px"
                        , Selector.style "top" "140px"
                        , Selector.style "width" "800px"
                        , Selector.style "font-family" "\"Savior1\""
                        , Selector.style "font-size" "48px"
                        , Selector.style "text-align" "left"
                        , Selector.style "transform" "translateX(0) rotate(-3.5deg)"
                        , Selector.style "transform-origin" "0 0"
                        ]
        , test "the camera moves it" <|
            \_ ->
                Engine.Ui.SceneText.view 2 (vec2 100 10) 0 [ note ]
                    |> Html.div []
                    |> Query.fromHtml
                    |> Query.find [ Selector.class "scene-text" ]
                    |> Query.has [ Selector.style "left" "90px", Selector.style "top" "120px" ]
        , test "centered, it hangs from its top center" <|
            \_ ->
                render 0 [ { note | align = SceneText.Center } ]
                    |> Query.find [ Selector.class "scene-text" ]
                    |> Query.has
                        [ Selector.style "text-align" "center"
                        , Selector.style "transform" "translateX(-50%) rotate(-3.5deg)"
                        , Selector.style "transform-origin" "50% 0"
                        ]
        , test "with no width, it doesn't wrap" <|
            \_ ->
                render 0 [ { note | width = Nothing } ]
                    |> Query.find [ Selector.class "scene-text" ]
                    |> Query.has [ Selector.style "width" "max-content" ]
        , test "a colored piece is a span in its color" <|
            \_ ->
                render 0 [ note ]
                    |> Query.find [ Selector.tag "span" ]
                    |> Query.has [ Selector.style "color" (Color.toCssString (Color.rgb255 0 128 0)), Selector.text "Photo. ✓" ]
        , test "a fade's cover fades it" <|
            \_ ->
                render 0.25 [ note ]
                    |> Query.find [ Selector.class "scene-text" ]
                    |> Query.has [ Selector.style "opacity" "0.75" ]
        ]
