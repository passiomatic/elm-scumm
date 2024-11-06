module Sprite exposing (Animation, Frame, Sprite(..), default, defaultAtlas, render)

{-| Game sprites.
-}

import AltMath.Vector2 exposing (Vec2)
import Canvas exposing (Renderable)
import Canvas.Settings as Settings exposing (Setting)
import Canvas.Settings.Advanced as Settings
import Canvas.Texture as Texture exposing (Texture)
import Direction exposing (Direction(..))
import List.Zipper as Zipper exposing (Zipper)
import Time exposing (Posix)


defaultTexture =
    "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABUAAAAVCAYAAACpF6WWAAAACXBIWXMAAAsTAAALEwEAmpwYAAAAhElEQVQ4jdXVMQ7AIAgFUOgdnTyfCx7yd2piGoFvagf/rC+iEBWA9N4hm1JKUTEz7IyZ4dp1wjGHo02V2uytm6IVSOGmKhXzpnHLj+AIDFEPzsAUfcMMSKEjzIA0+oBsV6ToeEIWDtFZyQzsotEdZrA7UdmjRLA7UUyWJ+pLzkH1jz/qBilRns9n2FZRAAAAAElFTkSuQmCC"


defaultAtlas =
    "default"


type Sprite
    = Animated Animation
    | Still Frame


type alias Animation =
    { frames : ( Frame, List Frame )
    , frameDuration : Int
    , frameCount : Int

    -- , offset : Point
    , side : Direction -- Side the sprite is drawn
    }


type alias Frame =
    { x : Float
    , y : Float
    , width : Float
    , height : Float
    }


default : Zipper ( Int, Sprite )
default =
    Zipper.singleton ( 0, Still { x = 0, width = 21, y = 0, height = 21 } )


render : Direction -> Posix -> Vec2 -> Sprite -> Texture -> Renderable
render dir time position sprite atlas =
    let
        p =
            ( position.x, position.y )
    in
    case sprite of
        Animated anim ->
            let
                -- ( x, y ) =
                --     anim.offset
                index =
                    modBy anim.frameCount (Time.posixToMillis time // anim.frameDuration)

                frame =
                    Texture.sprite (frameAt index anim.frames) atlas

                transformation =
                    case ( dir, anim.side ) of
                        ( West, East ) ->
                            Settings.transform [ Settings.scale -1 1 ]

                        ( East, West ) ->
                            Settings.transform [ Settings.scale -1 1 ]

                        _ ->
                            Settings.transform [ Settings.scale 1 1 ]
            in
            Canvas.texture [ transformation ] p frame

        Still frame ->
            Canvas.texture [] p (Texture.sprite frame atlas)


frameAt : Int -> ( Frame, List Frame ) -> Frame
frameAt index ( head, rest ) =
    case index of
        0 ->
            head

        _ ->
            List.drop (index - 1) rest
                |> List.head
                |> Maybe.withDefault head
