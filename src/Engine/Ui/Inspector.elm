module Engine.Ui.Inspector exposing (view)

{-| The debug inspector: a panel on the right of the page, over the game,
showing the selected actor and the current scene as they are now. It
comes and goes with the debug overlay (the `d` key, in `Main`), whose name
tags pick the actor (`Engine.Ui.DebugOverlay`).

Read-only, and redrawn every frame, so a walking actor's position follows
it. Its controls look like Scene Studio's (`misc/tools.css`); where the
panel sits is its own, inline.

-}

import Engine.Actor as Actor exposing (Actor)
import Engine.Camera exposing (Camera)
import Engine.Scene as Scene exposing (Scene)
import Html exposing (Html)
import Html.Attributes exposing (class, style)


{-| The panel: the `selected` actor's rows, then the scene's and the
camera's.
-}
view : { selected : Maybe Actor, scene : Scene, camera : Camera } -> Html msg
view { selected, scene, camera } =
    Html.aside
        [ class "tool-panel"
        , style "position" "fixed"
        , style "top" "0"
        , style "right" "0"
        , style "width" "20rem"
        , style "height" "100vh"
        , style "box-sizing" "border-box"
        , style "overflow-y" "auto"
        , style "border-left" "1px solid #ccc"
        , style "z-index" "100"
        ]
        [ section "Object"
            (case selected of
                Just actor ->
                    table (Actor.inspect actor)

                Nothing ->
                    Html.p
                        [ style "margin" "0"
                        , style "color" "#666"
                        , style "font-style" "italic"
                        ]
                        [ Html.text "Click an actor's name tag to inspect it." ]
            )
        , section "Scene" (table (Scene.inspect scene ++ cameraRows camera))
        ]


cameraRows : Camera -> List ( String, String )
cameraRows camera =
    [ ( "Camera", String.fromInt (round camera.center.x) ++ ", " ++ String.fromInt (round camera.center.y) )
    , ( "View", String.fromInt (round camera.width) ++ "×" ++ String.fromInt (round camera.height) )
    ]


section : String -> Html msg -> Html msg
section title content =
    Html.section [ style "padding" "0.75rem" ]
        [ Html.h2 [ class "tool-title", style "margin" "0 0 0.75rem 0" ] [ Html.text title ]
        , content
        ]


table : List ( String, String ) -> Html msg
table rows =
    Html.table [ class "tool-table" ]
        (List.map
            (\( label, value ) ->
                Html.tr []
                    [ Html.th [] [ Html.text label ]
                    , Html.td [] [ Html.text value ]
                    ]
            )
            rows
        )
