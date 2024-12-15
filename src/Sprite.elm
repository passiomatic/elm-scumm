module Sprite exposing
    ( Animation
    , Frame
    , Side(..)
    , Sprite(..)
    , default
    , defaultAtlas
    , defaultTexture
    , indexFromDirection
    , render
    , renderIcon
    , walkIndex
    )

{-| Game sprites.
-}

import AltMath.Vector2 as Vector2 exposing (Vec2)
import AltMath.Vector2.Extra as Vector2
import Canvas exposing (Renderable)
import Canvas.Settings as Settings exposing (Setting)
import Canvas.Settings.Advanced as Settings exposing (Transform)
import Canvas.Texture as Texture exposing (Texture)
import Direction exposing (Direction(..))
import List.Zipper as Zipper exposing (Zipper)
import Time exposing (Posix)


walkIndex =
    10


iconIndex =
    100


defaultTexture =
    "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABUAAAAVCAYAAACpF6WWAAAACXBIWXMAAAsTAAALEwEAmpwYAAAAhElEQVQ4jdXVMQ7AIAgFUOgdnTyfCx7yd2piGoFvagf/rC+iEBWA9N4hm1JKUTEz7IyZ4dp1wjGHo02V2uytm6IVSOGmKhXzpnHLj+AIDFEPzsAUfcMMSKEjzIA0+oBsV6ToeEIWDtFZyQzsotEdZrA7UdmjRLA7UUyWJ+pLzkH1jz/qBilRns9n2FZRAAAAAElFTkSuQmCC"


defaultAtlas =
    "default"


type Sprite
    = Animated Animation
    | Still Frame Direction


{-| Side the sprite is drawn.
-}
type Side  
    = Left
    | Right
    | Any


type alias Animation =
    { frames : ( Frame, List Frame )
    , frameDuration : Int
    , frameCount : Int
    , side : Direction
    }


type alias Frame =
    { x : Float
    , y : Float
    , width : Float
    , height : Float
    }


default : Zipper ( Int, Sprite )
default =
    Zipper.singleton ( 0, Still { x = 0, width = 21, y = 0, height = 21 } East )


indexFromDirection : Vec2 -> Int
indexFromDirection =
    Vector2.toDirection >> Direction.toInt


render : Direction -> Posix -> Vec2 -> Sprite -> Texture -> Renderable
render dir time position sprite atlas =
    case sprite of
        Animated anim ->
            let
                index =
                    modBy anim.frameCount (Time.posixToMillis time // anim.frameDuration)

                sprite_ =
                    Texture.sprite (frameAt index anim.frames) atlas
            in
            renderHelp dir anim.side position sprite_

        Still frame side ->
            let
                f =
                    Texture.sprite frame atlas
            in
            renderHelp dir side position f


renderIcon : Vec2 -> Sprite -> Texture -> Renderable
renderIcon position sprite atlas =
    let
        icon =
            case sprite of
                Animated anim ->
                    -- Just in case we forget to pass a still image as icon
                    --   we pick up the first frame of an animated sprite
                    Texture.sprite (frameAt 0 anim.frames) atlas

                Still frame _ ->
                    Texture.sprite frame atlas
    in
    Canvas.texture [] ( position.x, position.y ) icon


renderHelp : Direction -> Direction -> Vec2 -> Texture -> Renderable
renderHelp dir side position frame =
    let
        { width, height } =
            Texture.dimensions frame

        t =
            Settings.translate (position.x + width / 2) (position.y + height / 2)

        s =
            case ( dir, side ) of
                ( West, East ) ->
                    Settings.scale -1 1

                ( East, West ) ->
                    Settings.scale -1 1

                _ ->
                    Settings.scale 1 1
    in
    -- Transformation is always applied to the origin, so:
    --   translate to the frame mid-point, apply scaling and
    --   draw it back at its top left corner
    Canvas.texture [ Settings.transform [ t, s ] ] ( -width / 2, -height / 2 ) frame



-- renderIconHelp : Vec2 -> Texture -> Renderable
-- renderIconHelp position frame =
--     let
--         { width, height } =
--             Texture.dimensions frame
--         t =
--             Settings.translate (position.x + width / 2) (position.y + height / 2)
--         s =
--             Settings.scale 1 1
--     in
--     Canvas.texture [ Settings.transform [ t, s ] ] ( -width / 2, -height / 2 ) frame


frameAt : Int -> ( Frame, List Frame ) -> Frame
frameAt index ( head, rest ) =
    case index of
        0 ->
            head

        _ ->
            List.drop (index - 1) rest
                |> List.head
                |> Maybe.withDefault head
