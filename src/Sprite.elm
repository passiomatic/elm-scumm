module Sprite exposing
    ( Animation
    , Atlas(..)
    , Frame
    , Side(..)
    , Sprite(..)
    , default
    , defaultAtlas
    , indexFromVector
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


defaultTexture =
    "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABUAAAAVCAYAAACpF6WWAAAACXBIWXMAAAsTAAALEwEAmpwYAAAAhElEQVQ4jdXVMQ7AIAgFUOgdnTyfCx7yd2piGoFvagf/rC+iEBWA9N4hm1JKUTEz7IyZ4dp1wjGHo02V2uytm6IVSOGmKhXzpnHLj+AIDFEPzsAUfcMMSKEjzIA0+oBsV6ToeEIWDtFZyQzsotEdZrA7UdmjRLA7UUyWJ+pLzkH1jz/qBilRns9n2FZRAAAAAElFTkSuQmCC"


defaultAtlas =
    FromUrl defaultTexture


type Sprite
    = Animated Animation
    | Still Frame Side


type Atlas
    = FromUrl String
    | Loaded Texture
    -- | Error_ String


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
    , side : Side
    }


type alias Frame =
    { x : Float
    , y : Float
    , width : Float
    , height : Float
    }


default : Zipper ( Int, Sprite )
default =
    Zipper.singleton ( 0, Still { x = 0, width = 21, y = 0, height = 21 } Right )


indexFromVector : Vec2 -> Int
indexFromVector =
    Vector2.toDirection >> Direction.toInt


render : Direction -> Posix -> Float -> Vec2 -> Vec2 -> Sprite -> Texture -> Renderable
render dir time scaleFactor position pivot sprite atlas =
    case sprite of
        Animated anim ->
            let
                index =
                    modBy anim.frameCount (Time.posixToMillis time // anim.frameDuration)

                sprite_ =
                    Texture.sprite (frameAt index anim.frames) atlas
            in
            renderHelp dir scaleFactor anim.side position pivot sprite_

        Still frame side ->
            let
                f =
                    Texture.sprite frame atlas
            in
            renderHelp dir scaleFactor side position pivot f


renderIcon : Vec2 -> Frame -> Texture -> Renderable
renderIcon position icon atlas =
    Canvas.texture [] ( position.x, position.y ) (Texture.sprite icon atlas)


renderHelp : Direction -> Float -> Side -> Vec2 -> Vec2 -> Texture -> Renderable
renderHelp dir scaleFactor side position pivot frame =
    let
        -- { width, height } =
        --     Texture.dimensions frame      

        absPivot =
            Vector2.add position pivot

        t =
            Settings.translate absPivot.x absPivot.y

        s =
            case ( dir, side ) of
                ( West, Right ) ->
                    Settings.scale -scaleFactor scaleFactor

                ( East, Left ) ->
                    Settings.scale -scaleFactor scaleFactor

                _ ->
                    Settings.scale scaleFactor scaleFactor
    in
    -- Transformation is always applied to the origin, so:
    --   translate to the frame pivot, apply scaling and
    --   draw it back at its top left corner
    Canvas.texture [ Settings.transform [ t, s ] ] ( -pivot.x, -pivot.y ) frame


frameAt : Int -> ( Frame, List Frame ) -> Frame
frameAt index ( head, rest ) =
    case index of
        0 ->
            head

        _ ->
            List.drop (index - 1) rest
                |> List.head
                |> Maybe.withDefault head
