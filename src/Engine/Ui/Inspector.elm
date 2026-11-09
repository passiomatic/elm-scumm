module Engine.Ui.Inspector exposing (Tab(..), view)

{-| The debug inspector: a panel on the right of the page, over the game,
showing the selected actor and the current scene as they are now. It
comes and goes with the debug overlay (the `d` key, in `Main`), whose name
tags pick the actor (`Engine.Ui.DebugOverlay`).

Two tabs, as Scene Studio's inspector: the selected actor's, and the
scene's with the camera. `Main` keeps which one shows, and moves to the
actor's when one is picked. `Accessibility.Tabs` gives them the WAI-ARIA
tabs roles and keyboard behavior (arrow keys, Home, End), and the focus
task `pickTab` carries.

Read-only, and redrawn every frame, so a walking actor's position follows
it. Its controls look like Scene Studio's (`misc/tools.css`); where the
panel sits is its own, inline.

-}

import Accessibility.Tabs as Tabs
import Browser.Dom as Dom
import Engine.Actor as Actor exposing (Actor)
import Engine.Camera exposing (Camera)
import Engine.Scene as Scene exposing (Scene)
import Html exposing (Html)
import Html.Attributes exposing (class, classList, style)
import Task exposing (Task)


{-| The inspector's tabs: the selected actor's, and the scene's.
-}
type Tab
    = ObjectTab
    | SceneTab


{-| The panel, on its `tab`. `pickTab` is what picking another one sends,
with the task that focuses it. `selected` comes with the verbs its Zak
table answers (`Actor.verbHandlers`). `scene` is `Nothing` until the game
leaves `Scene.void`.
-}
view :
    { tab : Tab
    , pickTab : Tab -> Task Dom.Error () -> msg
    , selected : Maybe { actor : Actor, verbs : List String }
    , scene : Maybe Scene
    , camera : Camera
    }
    -> Html msg
view config =
    Html.aside
        [ class "tool-panel"

        -- `tool-panel`'s background, at 80%: the scene shows through.
        , style "background" "rgb(238 238 238 / 0.9)"
        , style "position" "fixed"
        , style "top" "0"
        , style "right" "0"
        , style "width" "20rem"
        , style "height" "100vh"
        , style "box-sizing" "border-box"
        , style "display" "flex"
        , style "flex-direction" "column"
        , style "border-left" "1px solid #ccc"
        , style "z-index" "100"
        ]
        [ Tabs.view
            (Tabs.html
                { container =
                    [ style "display" "flex"
                    , style "flex-direction" "column"
                    , style "flex" "1"
                    , style "min-height" "0"
                    ]
                , tabList =
                    [ style "display" "flex"
                    , style "border-bottom" "1px solid #ccc"
                    ]
                , tab =
                    \isActive ->
                        [ classList [ ( "tool-tab", True ), ( "tool-tab--active", isActive ) ]
                        , style "flex" "1"
                        ]
                , panel =
                    \isActive ->
                        if isActive then
                            [ style "flex" "1"
                            , style "min-height" "0"
                            , style "overflow-y" "auto"
                            , style "padding" "0.75rem"
                            ]

                        else
                            [ style "display" "none" ]
                }
            )
            { label = Tabs.label "Inspector"
            , tabs =
                [ { tag = ObjectTab
                  , id = "inspector-object"
                  , label = Html.text "Object"
                  , panel = objectPanel config.selected
                  , focusable = config.selected == Nothing
                  }
                , { tag = SceneTab
                  , id = "inspector-scene"
                  , label = Html.text "Scene"
                  , panel = scenePanel config.scene config.camera
                  , focusable = config.scene == Nothing
                  }
                ]
            , active = config.tab
            , onChange = config.pickTab
            , orientation = Tabs.Horizontal
            , activation = Tabs.Automatic
            }
        ]


objectPanel : Maybe { actor : Actor, verbs : List String } -> Html msg
objectPanel selected =
    case selected of
        Just { actor, verbs } ->
            Html.div []
                [ table (Actor.inspect actor)
                , Html.h3 [ class "tool-title", style "margin" "1rem 0 0.5rem" ] [ Html.text "Verbs" ]
                , if List.isEmpty verbs then
                    note "None."

                  else
                    Html.ul
                        [ style "margin" "0"
                        , style "padding" "0"
                        , style "list-style" "none"
                        ]
                        (List.map (\verb -> Html.li [ style "padding" "0.25rem 0.5rem" ] [ Html.text verb ]) verbs)
                ]

        Nothing ->
            note "Click an actor's name tag to inspect it."


scenePanel : Maybe Scene -> Camera -> Html msg
scenePanel maybeScene camera =
    case maybeScene of
        Just scene ->
            table (Scene.inspect scene ++ cameraRows camera)

        Nothing ->
            note "No scene yet."


cameraRows : Camera -> List ( String, String )
cameraRows camera =
    [ ( "Camera", String.fromInt (round camera.center.x) ++ ", " ++ String.fromInt (round camera.center.y) )
    , ( "View", String.fromInt (round camera.width) ++ "×" ++ String.fromInt (round camera.height) )
    ]


note : String -> Html msg
note text =
    Html.p
        [ style "margin" "0"
        , style "color" "#666"
        , style "font-style" "italic"
        ]
        [ Html.text text ]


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
