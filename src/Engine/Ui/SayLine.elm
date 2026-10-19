module Engine.Ui.SayLine exposing (view)

{-| The line an actor is saying, on screen in its `talk_color`: DeloresDev's
sayline (`_startSayline`/`_doneSayline`, `SystemHelpers.dinky:1048-1080`),
TWP's `_sayNode` (`Talking::say`, `motor.cpp`).

Placed as TWP places it, centered just above the actor's hotspot.
DeloresDev's own `_startSayline` puts it near the top of the screen
instead, centered, at 90% of its height (its y points up).

Not ported yet: TWP keeps the line on screen, which needs its size.

-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Color
import Engine.Actor as Actor exposing (Actor)
import Engine.Motor as Motor
import Html as H exposing (Html)
import Html.Attributes as A


{-| The lines of every actor in `actors` that is talking. `scaling` is the
scene's screen pixels per scene pixel, and `translation` the camera's.
-}
view : Float -> Vec2 -> List Actor -> List (Html msg)
view scaling translation actors =
    List.filterMap (sayLineView scaling translation) actors


{-| `.say-line`'s CSS sits the line on the middle of the hotspot's top
edge (`Actor.absHotspot`), centered.
-}
sayLineView : Float -> Vec2 -> Actor -> Maybe (Html msg)
sayLineView scaling translation actor =
    Motor.sayLine actor
        |> Maybe.map
            (\{ text, color } ->
                let
                    hotspot =
                        Actor.absHotspot actor

                    position =
                        vec2 (hotspot.x + hotspot.width / 2) hotspot.y
                            |> (\point -> Vector2.sub point translation)
                            |> Vector2.scale scaling
                in
                H.div
                    [ A.class "say-line"
                    , A.style "left" (String.fromFloat position.x ++ "px")
                    , A.style "top" (String.fromFloat position.y ++ "px")
                    ]
                    [ H.div
                        [ A.class "say-line__text"
                        , A.style "color" (Color.toCssString color)
                        ]
                        [ H.text text ]
                    ]
            )
