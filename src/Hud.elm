module Hud exposing (init, nextItemPosition, render)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Artwork.Items as Items
import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor)
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Sprite


iconSize =
    20


padding =
    3


margin =
    4


gap =
    3


backgroundColor =
    Color.rgba 0 0 0 0.6


init : Float -> Float -> Rect
init width height =
    Rect (vec2 margin (height - margin - padding * 2 - iconSize)) (width - margin * 2) (padding * 2 + iconSize)


render : Rect -> List Actor -> Dict String Texture -> Renderable
render rect items textures =
    Canvas.group []
        (Canvas.shapes [ Settings.fill backgroundColor ]
            [ Canvas.rect (Vector2.toPoint rect.position) rect.width rect.height
            ]
            :: List.map
                (\a ->
                    let
                        ( _, sprite ) =
                            Zipper.findFirst (\( i, _ ) -> i == Items.iconSpriteIndex) a.sprites
                                -- Fall back to first sprite
                                |> Maybe.withDefault a.sprites
                                |> Zipper.current
                    in
                    case Dict.get a.atlasUrl textures of
                        Just atlas ->
                            Sprite.renderIcon a.position sprite atlas

                        Nothing ->
                            -- Display a fallback purple block when missing texture
                            Canvas.shapes [ Settings.fill Color.purple ] [ Canvas.rect (Vector2.toPoint a.position) iconSize iconSize ]
                )
                items
        )


nextItemPosition : Rect -> Int -> Vec2
nextItemPosition { position } count =
    let
        x =
            position.x + padding + toFloat count * (iconSize + gap)

        y =
            position.y + padding
    in
    vec2 x y
