module Fx exposing (Fx(..), render, blindsDuration)

import Canvas exposing (Renderable)
import Canvas.Settings as Settings exposing (..)
import Color exposing (Color)


type Fx
    = BlindsDown Float
    | BlindsUp Float
    | NoFx


backgroundColor =
    Color.rgb (26 / 255) (39 / 255) (59 / 255)


{-| Interpolate from one value to another.
-}
lerp : Float -> Float -> Float -> Float
lerp start end fraction =
    (end - start) * fraction + start


blindsDuration =
    0.4


blinds =
    8


render : Fx -> Float -> Float -> Renderable
render fx width height =
    case fx of
        BlindsDown timeout ->
            let
                fraction =
                    (blindsDuration - timeout) / blindsDuration

                maxBlindHeight =
                    height / blinds

                blindHeight =
                    lerp 0 maxBlindHeight fraction

                rects =
                    List.range 0 7
                        |> List.map (\index -> Canvas.rect ( 0, toFloat index * maxBlindHeight ) width blindHeight)
            in
            Canvas.shapes [ Settings.fill backgroundColor ] rects

        BlindsUp timeout ->
            let
                fraction =
                    (blindsDuration - timeout) / blindsDuration

                maxBlindHeight =
                    height / blinds

                blindHeight =
                    lerp maxBlindHeight 0 fraction

                rects =
                    List.range 0 7
                        |> List.map (\index -> Canvas.rect ( 0, toFloat index * maxBlindHeight ) width blindHeight)
            in
            Canvas.shapes [ Settings.fill backgroundColor ] rects


        NoFx ->
            Canvas.shapes [] []