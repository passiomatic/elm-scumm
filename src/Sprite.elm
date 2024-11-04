module Sprite exposing (Animation, Frame, Sprite(..), render)

{-| Game sprites.
-}

import AltMath.Vector2 exposing (Vec2)
import Canvas exposing (Renderable)
import Canvas.Settings as Settings exposing (Setting)
import Canvas.Settings.Advanced as Settings
import Canvas.Texture as Texture exposing (Texture)
import Direction exposing (Direction(..))
import Time exposing (Posix)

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



-- heroWalkEast : Sprite
-- heroWalkEast =
--     Animated
--         { frameDuration = 142
--         , frameCount = 8
--         -- , offset = ( 0, 3 )
--         , side = East
--         , frames = Hero.heroWalkEastFrames
--         }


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
                    modBy anim.frameCount ((Time.posixToMillis time) // anim.frameDuration)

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
