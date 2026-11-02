module Engine.Ui.SceneText exposing (view)

{-| The texts a scene draws over itself (`Scene.draw_text`,
`Engine.SceneText`), as HTML over the canvas, styled inline from each
text's look. `.scene-text`'s CSS keeps what every text shares: spaces and
line breaks as written, no pointer events.

The scene's fades draw on the canvas, under the texts, so a text takes the
fade's cover as its opacity instead, and goes with the scene.

-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Color
import Engine.SceneText exposing (Align(..), Piece, SceneText)
import Html as H exposing (Html)
import Html.Attributes as A


{-| `texts`, at `scaling` screen pixels per scene pixel, under a camera
at `translation`, `cover` (0 to 1) of the screen covered by a fade.
-}
view : Float -> Vec2 -> Float -> List SceneText -> List (Html msg)
view scaling translation cover texts =
    List.map (textView scaling translation (1 - cover)) texts


{-| The text's box hangs from `at` by the point of its top edge `align`
picks, and turns about it.
-}
textView : Float -> Vec2 -> Float -> SceneText -> Html msg
textView scaling translation opacity text =
    let
        at =
            Vector2.scale scaling (Vector2.sub text.at translation)

        ( shift, origin ) =
            case text.align of
                Left ->
                    ( "0", "0 0" )

                Center ->
                    ( "-50%", "50% 0" )

                Right ->
                    ( "-100%", "100% 0" )
    in
    H.div
        ([ A.class "scene-text"
         , A.style "left" (px at.x)
         , A.style "top" (px at.y)
         , A.style "width" (Maybe.withDefault "max-content" (Maybe.map (\width -> px (width * scaling)) text.width))
         , A.style "font-family" ("\"" ++ text.font ++ "\"")
         , A.style "font-size" (px (text.size * scaling))
         , A.style "color" (Color.toCssString text.color)
         , A.style "text-align" (alignName text.align)
         , A.style "transform" ("translateX(" ++ shift ++ ") rotate(" ++ String.fromFloat text.rotation ++ "deg)")
         , A.style "transform-origin" origin
         ]
            ++ (if opacity < 1 then
                    [ A.style "opacity" (String.fromFloat opacity) ]

                else
                    []
               )
        )
        (List.map pieceView text.pieces)


pieceView : Piece -> Html msg
pieceView piece =
    case piece.color of
        Just color ->
            H.span [ A.style "color" (Color.toCssString color) ] [ H.text piece.text ]

        Nothing ->
            H.text piece.text


alignName : Align -> String
alignName align =
    case align of
        Left ->
            "left"

        Center ->
            "center"

        Right ->
            "right"


px : Float -> String
px value =
    String.fromFloat value ++ "px"
