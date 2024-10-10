module WalkableArea exposing (main)

import Browser
import Browser.Events exposing (onAnimationFrameDelta)
import Canvas exposing (..)
import Canvas.Settings exposing (..)
import Canvas.Settings.Advanced exposing (..)
import Canvas.Settings.Text exposing (..)
import Canvas.Texture as Texture exposing (Texture)
import Color exposing (Color)
import Html exposing (Html)
import Html.Attributes
import Random
import Time exposing (Posix)
import Html.Events.Extra.Mouse as Mouse


main : Program () Model Msg
main =
    Browser.element { init = init, update = update, subscriptions = subscriptions, view = view }


subscriptions : Model -> Sub Msg
subscriptions model =
    onAnimationFrameDelta AnimationFrame


h : number
h =
    500


w : number
w =
    spriteSheetCellSize * 8


padding : number
padding =
    20


type alias Model =
    { frame : Float
    , sprites : Load Sprites
    }


type Load a
    = Loading
    | Success a
    | Failure


type alias Sprites =
    { sheet : Texture
    , floor : Texture
    , player :
        { standby : Texture
        , up : Texture
        , down : Texture
        }
    }


type Msg
    = AnimationFrame Float
    | TextureLoaded (Maybe Texture)
    | ClickedAt ( Float, Float )


init : () -> ( Model, Cmd Msg )
init _ =
    ( { frame = 0, sprites = Loading }
    , Cmd.none
    )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        AnimationFrame delta ->
            ( { model | frame = model.frame + delta / 10 }
            , Cmd.none
            )

        ClickedAt point ->
            let
                _ = Debug.log "p" point
            in            
            ( model
            , Cmd.none
            )      
            
        TextureLoaded Nothing ->
            ( { model | sprites = Failure }
            , Cmd.none
            )

        TextureLoaded (Just texture) ->
            ( { model
                | sprites =
                    let
                        sprite x y t =
                            Texture.sprite
                                { x = x * (spriteSheetCellSize + spriteSheetCellSpace)
                                , y = y * (spriteSheetCellSize + spriteSheetCellSpace)
                                , width = spriteSheetCellSize
                                , height = spriteSheetCellSize
                                }
                                t
                    in
                    Success
                        { sheet = texture
                        , floor = sprite 2 0 texture
                        , player =
                            { standby = sprite 23 0 texture
                            , up = sprite 24 1 texture
                            , down = sprite 27 1 texture
                            }
                        }
              }
            , Cmd.none
            )


textures : List (Texture.Source Msg)
textures =
    [ Texture.loadFromImageUrl "../art/vector_complete.svg" TextureLoaded
    ]


numOfPlayers =
    5


spriteSheetCellSize =
    64


spriteSheetCellSpace =
    10

view : Model -> Html Msg
view model =
    Canvas.toHtmlWith
        { width = w
        , height = h
        , textures = textures
        }
        [ Mouse.onClick (.offsetPos >> ClickedAt) ]
        (shapes [ fill (Color.rgb 0.85 0.92 1) ] [ rect ( 0, 0 ) w h ]
            :: (case model.sprites of
                    Loading ->
                        renderSprites model.frame 

                    Success ss ->
                        [ renderText "Failed to load sprite sheet!" ]

                    Failure ->
                        [ renderText "Failed to load sprite sheet!" ]
               )
        )


renderText : String -> Renderable
renderText txt =
    text
        [ font { size = 48, family = "sans-serif" }
        , align Center
        , maxWidth w
        ]
        ( w / 2, h / 2 - 24 )
        txt


renderSprites : Float  -> List Renderable
renderSprites frame =
    let
        bg =
            let
                c =
                    Color.rgba 0 0 0 0.45

                t x y =
                    transform [ translate x y, rotate (degrees 45) ]

                wrap : Float -> Float -> Float -> Float
                wrap n width speed =
                    ((n - frame * speed |> round |> modBy (round (w + width * 2))) |> toFloat) - width

                bgRect : Float -> Float -> Float -> Renderable
                bgRect x y width =
                    shapes [ fill c, t (wrap x width (5 - (width * 4 / 400))) y ] [ rect ( 0, 0 ) width width ]
            in
            [ bgRect 0 20 150
            , bgRect 200 300 150
            , bgRect 50 150 40
            , bgRect 350 320 40
            , bgRect 100 200 70
            , bgRect 400 20 70
            , bgRect 150 250 100
            , bgRect 370 400 100
            , bgRect 350 200 200
            , bgRect 75 500 200
            , bgRect 450 50 300
            , bgRect 550 350 400
            ]
    in
    bg