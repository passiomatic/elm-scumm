module Hud exposing (init, nextItemPosition, render)

import AltMath.Vector2 as Vector2 exposing (Vec2, vec2)
import AltMath.Vector2.Extra as Vector2
import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)
import Direction exposing (Direction(..))
import Engine exposing (Actor, ActorId)
import Geometry exposing (Rect)
import List.Zipper as Zipper exposing (Zipper)
import Phosphor exposing (export)
import Sprite exposing (Atlas(..))


fontFamily =
    "Invasion, system-ui, sans-serif"


verbFontSize =
    6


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


{-| Inventory items (the icon row `Engine.inventory actors` would supply)
are deliberately not rendered -- not needed for now. The verb line and
its backing bar still render; `hud`'s own geometry is still used for
hit-testing (`Main.elm`'s `MouseMoved`), independent of what's drawn.
-}
render : { a | hud : Rect, actors : Dict ActorId Actor, verbLine : String } -> Renderable
render { hud, actors, verbLine } =
    Canvas.group []
        -- Put verb line on top
        [ renderTextAt (vec2 (margin + hud.width / 2) (hud.position.y - 3)) verbLine
        -- , Canvas.shapes [ Settings.fill backgroundColor ]
        --     [ Canvas.rect (Vector2.toPoint hud.position) hud.width hud.height
        --     ]
        ]


renderTextAt : Vec2 -> String -> Renderable
renderTextAt position text =
    Canvas.text
        [ Text.font { size = verbFontSize, family = fontFamily }
        , Text.align Text.Center
        , Settings.fill Color.white
        ]
        (Vector2.toPoint position)
        text


nextItemPosition : Rect -> Int -> Vec2
nextItemPosition { position } count =
    let
        x =
            position.x + padding + toFloat count * (iconSize + gap)

        y =
            position.y + padding
    in
    vec2 x y
