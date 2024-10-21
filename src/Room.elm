module Room exposing (Room, render)

import Canvas exposing (Point, Renderable)
import Canvas.Settings exposing (..)
import Canvas.Settings.Text as Text
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Dict exposing (Dict)


type alias ID =
    String


type alias Room =
    { id : ID
    , top : Float
    , left : Float
    , width : Float
    , height : Float

    -- , tags : Tags
    , actors : List ID
    , walkZone : List Point

    --, onEnter : ID -> WorldModel -> WorldModel
    --, onExit : ID -> WorldModel -> WorldModel
    }


canvasHeight : Float
canvasHeight =
    756


canvasWidth : Float
canvasWidth =
    1344


render : Maybe String -> Dict String Texture -> Renderable
render maybeName textures =
    case maybeName of
        Just name ->
            case Dict.get name textures of
                Just texture ->
                    Canvas.group []
                        [ Canvas.texture [] ( 0, 0 ) texture
                        , renderLabel name
                        ]

                Nothing ->
                    Canvas.group []
                        [ Canvas.shapes [ fill Color.purple ] [ Canvas.rect ( 0, 0 ) canvasWidth canvasHeight ]
                        , renderLabel name
                        ]

        Nothing ->
            Canvas.shapes [ fill Color.purple ] [ Canvas.rect ( 0, 0 ) canvasWidth canvasHeight ]


renderLabel : String -> Renderable
renderLabel text =
    Canvas.text
        [ Text.font { size = 12, family = "sans-serif" }
        , Canvas.Settings.fill Color.white
        ]
        ( 8, canvasHeight - 12 )
        text
