module Engine.Ui.DebugOverlay exposing (view)

{-| Development aids drawn over the scene, in HTML and SVG: what the
engine is working with, so it can be checked by eye against the art.

  - **Hotspots:** a thin red box around every actor's absolute hotspot
    (`Actor.absHotspot`), labeled with its name, to check a click's target
    area against where it's authored. Clicking a name tag selects that
    actor for the inspector (`Engine.Ui.Inspector`), its box in yellow.
  - **Walkboxes:** the scene's walkboxes in green (`scene.walkboxes`, the
    same polygons `Engine.Actor.walkTo` and `Engine.Pathfinding` route
    through), the ones a script has disabled (`Scene.set_walkbox_enabled`)
    in dashed gray, every walking actor's remaining legs as a dashed red line,
    and every actor's anchor point (`Actor.absAnchor`, its feet) as a
    small blue cross, like the reference engine's own debug view.

Everything uses the same scene-to-screen transform as the rendered scene,
`(point - translation) * scaling`, so it lines up with what's drawn
underneath, and ignores the mouse (`pointer-events: none`), except the name
tags, so the game plays on under it. The game shows or hides all of it at
once (the `d` key, in `Main`).

-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import Engine.Actor as Actor exposing (Actor, ActorId)
import Engine.Rect as Rect exposing (Rect)
import Engine.Scene exposing (Scene)
import Html as H exposing (Html)
import Html.Attributes as A
import Html.Events as Events
import Json.Decode as Decode
import Set
import Svg
import Svg.Attributes as SvgA


{-| Every aid, over `scene` and its `actors`. `scaling` and `translation`
place a scene point on screen, as the rendered scene does; `actorSize` is
an actor's costume size, which its anchor point needs. `select` is what a
click on a name tag sends, and `selected` the actor shown as selected.
-}
view :
    { scaling : Float
    , translation : Vec2
    , actorSize : Actor -> Vec2
    , select : ActorId -> msg
    , selected : Maybe ActorId
    }
    -> Scene
    -> List Actor
    -> List (Html msg)
view placement scene actors =
    hotspots placement actors ++ walkboxes placement scene actors


{-| The hotspots of the characters and objects, and the zones of the
triggers (`Actor.absHotspot`). One with no size (a new character's, a
created object's) gets no box, so they don't each draw a stray 0x0 one.
-}
hotspots : { a | scaling : Float, translation : Vec2, select : ActorId -> msg, selected : Maybe ActorId } -> List Actor -> List (Html msg)
hotspots { scaling, translation, select, selected } actors =
    actors
        |> List.filterMap
            (\actor ->
                Actor.absHotspot actor
                    |> Maybe.andThen
                        (\rect ->
                            if rect.width == 0 && rect.height == 0 then
                                Nothing

                            else
                                Just (hotspot scaling translation (select actor.id) (selected == Just actor.id) actor.name rect)
                        )
            )


{-| One actor's box and name tag. The tag takes the press that selects
the actor, and stops it, so the scene doesn't also get it as a click.
-}
hotspot : Float -> Vec2 -> msg -> Bool -> String -> Rect -> Html msg
hotspot scaling translation select isSelected name rect =
    let
        p =
            Vector2.sub (Vector2.vec2 rect.x rect.y) translation
                |> Vector2.scale scaling

        color =
            if isSelected then
                "yellow"

            else
                "red"
    in
    H.div
        [ A.style "position" "absolute"
        , A.style "left" (String.fromFloat p.x ++ "px")
        , A.style "top" (String.fromFloat p.y ++ "px")
        , A.style "width" (String.fromFloat (rect.width * scaling) ++ "px")
        , A.style "height" (String.fromFloat (rect.height * scaling) ++ "px")
        , A.style "border" ("1px solid " ++ color)
        , A.style "box-sizing" "border-box"
        , A.style "pointer-events" "none"
        , A.style "z-index" "5"
        ]
        [ H.div
            [ Events.stopPropagationOn "mousedown" (Decode.succeed ( select, True ))
            , Events.custom "contextmenu" (Decode.succeed { message = select, stopPropagation = True, preventDefault = True })
            , A.style "pointer-events" "auto"
            , A.style "cursor" "pointer"
            , A.style "position" "absolute"
            , A.style "left" "0"
            , A.style "top" "-14px"
            , A.style "color" color
            , A.style "background" "rgba(0,0,0,0.6)"
            , A.style "font-size" "11px"
            , A.style "line-height" "13px"
            , A.style "white-space" "nowrap"
            , A.style "padding" "0 2px"
            ]
            [ H.text name ]
        ]


{-| The walkboxes, walk paths and anchor points, in one SVG layer over the
whole scene.
-}
walkboxes : { a | scaling : Float, translation : Vec2, actorSize : Actor -> Vec2 } -> Scene -> List Actor -> List (Html msg)
walkboxes { scaling, translation, actorSize } scene actors =
    let
        toScreen p =
            Vector2.sub p translation |> Vector2.scale scaling

        pointsAttr points =
            points
                |> List.map (\p -> String.fromFloat p.x ++ "," ++ String.fromFloat p.y)
                |> String.join " "

        walkboxOutlines =
            scene.walkboxes
                |> List.map
                    (\walkbox ->
                        let
                            style =
                                if Maybe.map (\name -> Set.member name scene.disabledWalkboxes) walkbox.name == Just True then
                                    [ SvgA.fill "none", SvgA.stroke "gray", SvgA.strokeDasharray "4 3" ]

                                else
                                    [ SvgA.fill "rgba(0, 255, 0, 0.08)", SvgA.stroke "lime" ]
                        in
                        Svg.polygon
                            (SvgA.points (pointsAttr (List.map toScreen walkbox.polygon)) :: SvgA.strokeWidth "1" :: style)
                            []
                    )

        walkPaths =
            actors
                |> List.filterMap
                    (\actor ->
                        case Actor.walkRoute actor of
                            [] ->
                                Nothing

                            route ->
                                Just
                                    (Svg.polyline
                                        [ SvgA.points (pointsAttr (List.map toScreen (actor.position :: route)))
                                        , SvgA.fill "none"
                                        , SvgA.stroke "red"
                                        , SvgA.strokeWidth "2"
                                        , SvgA.strokeDasharray "4 3"
                                        ]
                                        []
                                    )
                    )

        anchorArmLength =
            5

        anchorMarkers =
            actors
                |> List.map
                    (\actor ->
                        let
                            p =
                                toScreen (Actor.absAnchor (actorSize actor) actor)
                        in
                        Svg.g []
                            [ Svg.line
                                [ SvgA.x1 (String.fromFloat (p.x - anchorArmLength))
                                , SvgA.y1 (String.fromFloat p.y)
                                , SvgA.x2 (String.fromFloat (p.x + anchorArmLength))
                                , SvgA.y2 (String.fromFloat p.y)
                                , SvgA.stroke "blue"
                                , SvgA.strokeWidth "1"
                                ]
                                []
                            , Svg.line
                                [ SvgA.x1 (String.fromFloat p.x)
                                , SvgA.y1 (String.fromFloat (p.y - anchorArmLength))
                                , SvgA.x2 (String.fromFloat p.x)
                                , SvgA.y2 (String.fromFloat (p.y + anchorArmLength))
                                , SvgA.stroke "blue"
                                , SvgA.strokeWidth "1"
                                ]
                                []
                            ]
                    )
    in
    [ Svg.svg
        [ A.style "position" "absolute"
        , A.style "left" "0"
        , A.style "top" "0"
        , A.style "width" "100%"
        , A.style "height" "100%"
        , A.style "pointer-events" "none"
        , A.style "z-index" "6"
        ]
        (walkboxOutlines ++ walkPaths ++ anchorMarkers)
    ]
