module Fx exposing (Fx, blindsDown, blindsUp, none, render, update)

import Canvas exposing (Renderable)
import Canvas.Settings as Settings exposing (..)
import Color exposing (Color)
import Geometry


backgroundColor =
    Color.rgb (26 / 255) (39 / 255) (59 / 255)


blindsDuration =
    0.4


blindCount =
    8


type Fx
    = Blinds Int Float
    | None


blindsUp : Fx
blindsUp =
    Blinds -1 blindsDuration


blindsDown : Fx
blindsDown =
    Blinds 1 blindsDuration


none : Fx
none =
    None


render : Fx -> Float -> Float -> Renderable
render fx width height =
    case fx of
        Blinds dir timeout ->
            let
                fraction =
                    (blindsDuration - timeout) / blindsDuration

                maxBlindHeight =
                    height / toFloat blindCount

                blindHeight =
                    if dir > 0 then
                        Geometry.lerp 0 maxBlindHeight fraction

                    else
                        Geometry.lerp maxBlindHeight 0 fraction

                rects =
                    List.range 0 (blindCount - 1)
                        |> List.map (\index -> Canvas.rect ( 0, toFloat index * maxBlindHeight ) width blindHeight)
            in
            Canvas.shapes [ Settings.fill backgroundColor ] rects

        None ->
            Canvas.shapes [] []


update : Float -> { a | fx : Fx, run : Bool } -> { a | fx : Fx, run : Bool }
update dt model =
    case model.fx of
        Blinds dir timeout ->
            if timeout > 0 then
                { model
                    | fx = Blinds dir (timeout - dt)
                    -- , run = False
                }

            else
                { model
                    | fx = None
                    , run = True
                }

        None ->
            model
