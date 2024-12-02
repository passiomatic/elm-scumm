module Hud exposing (init, render)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Artwork.Items as Items
import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Game exposing (Actor, ActorId, Room, RoomId, WorldChange)
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Sprite
import Time exposing (Posix)


iconSize =
    20


padding =
    3


margin =
    6


gap =
    4


backgroundColor =
    Color.rgba 0 0 0 0.6


init w h =
    Rect (vec2 margin (h - margin - padding * 2 - iconSize)) (w - margin * 2) (padding * 2 + iconSize)


render : Float -> Float -> List Actor -> Dict String Texture -> Renderable
render w h items textures =
    Canvas.group []
        (Canvas.shapes [ Settings.fill backgroundColor ]
            [ Canvas.rect ( margin, h - margin - padding * 2 - iconSize ) (w - margin * 2) (padding * 2 + iconSize)
            ]
            :: List.indexedMap
                (\index a ->
                    let
                        x =
                            margin + padding + toFloat index * (iconSize + gap)

                        y =
                            h - margin - padding - iconSize

                        ( _, sprite ) =
                            Zipper.findFirst (\( i, _ ) -> i == Items.iconSpriteIndex) a.sprites
                                -- Fall back to first sprite
                                |> Maybe.withDefault a.sprites
                                |> Zipper.current
                    in
                    case Dict.get a.atlasUrl textures of
                        Just atlas ->
                            Sprite.renderIcon (vec2 x y) sprite atlas

                        Nothing ->
                            -- Display a fallback purple block when missing texture
                            Canvas.shapes [ Settings.fill Color.purple ] [ Canvas.rect ( x, y ) iconSize iconSize ]
                )
                items
        )
