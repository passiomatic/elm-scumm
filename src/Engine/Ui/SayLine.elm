module Engine.Ui.SayLine exposing (view)

{-| The line an actor is saying, on screen in its `talk_color`: DeloresDev's
sayline (`_startSayline`/`_doneSayline`, `SystemHelpers.dinky:1048-1080`),
TWP's `_sayNode` (`Talking::say`, `motor.cpp`).

Placed as TWP places it, centered just above the actor's hotspot, at most
3/4 of the screen wide, and kept on screen (`Engine.Ui.Placement.above`).
DeloresDev's own `_startSayline` puts it near the top of the screen
instead, centered, at 90% of its height (its y points up).

-}

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import Color
import Engine.Actor as Actor exposing (Actor)
import Engine.Motor as Motor
import Engine.Ui.Placement as Placement
import Html as H exposing (Html)
import Html.Attributes as A


{-| How close to the screen's edges a line can get, in screen pixels, as
in TWP.
-}
margin : Float
margin =
    10


{-| How wide a line can get before it wraps, as a share of the screen's
width: TWP's `SCREEN_WIDTH * 3 / 4`.
-}
maxWidthRatio : Float
maxWidthRatio =
    0.75


{-| The lines of every actor in `actors` that is talking. `screen` is the
screen's size and `scaling` its pixels per scene pixel, both in screen
pixels, and `translation` the camera's.
-}
view : { width : Float, height : Float } -> Float -> Vec2 -> List Actor -> List (Html msg)
view screen scaling translation actors =
    List.filterMap (sayLineView screen scaling translation) actors


{-| The line sits on the middle of the hotspot's top edge
(`Actor.absHotspot`). `.say-line`'s CSS sits the text on the bottom of its
box (`Placement.above`).
-}
sayLineView : { width : Float, height : Float } -> Float -> Vec2 -> Actor -> Maybe (Html msg)
sayLineView screen scaling translation actor =
    Motor.sayLine actor
        |> Maybe.map
            (\{ text, color } ->
                let
                    hotspot =
                        Actor.absHotspot actor

                    box =
                        vec2 (hotspot.x + hotspot.width / 2) hotspot.y
                            |> (\point -> Vector2.sub point translation)
                            |> Vector2.scale scaling
                            |> Placement.above screen margin
                in
                H.div
                    [ A.class "say-line"
                    , A.classList [ ( "say-line--from-right", box.fromRight ) ]
                    , A.style "left" (px box.left)
                    , A.style "top" (px box.top)
                    , A.style "width" (px box.width)
                    , A.style "height" (px box.height)
                    ]
                    [ H.div
                        [ A.class "say-line__text"
                        , A.style "max-width" (px (screen.width * maxWidthRatio))
                        , A.style "color" (Color.toCssString color)
                        ]
                        [ H.text text ]
                    ]
            )


px : Float -> String
px value =
    String.fromFloat value ++ "px"
