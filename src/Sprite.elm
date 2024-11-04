module Sprite exposing (render, Sprite(..), Animation, Frame)

{-| Game sprites.
-}

import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings exposing (Setting)
import Canvas.Settings.Advanced as Advanced
import Canvas.Texture as Texture exposing (Texture)
import Direction exposing (Direction(..))
-- import Frames.Hero as Hero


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


-- heroWalkWest : Sprite
-- heroWalkWest =
--     Animated
--         { frameDuration = 142
--         , frameCount = 8

--         -- , offset = ( 0, 3 )
--         , side = East
--         , frames = Hero.heroWalkEastFrames
--         }


render : Direction -> Int -> Point -> Sprite -> Texture -> Renderable
render dir time position sprite atlas =
    case sprite of
        Animated anim ->
            let
                -- ( x, y ) =
                --     anim.offset
                index =
                    modBy anim.frameCount (time // anim.frameDuration)

                frame =
                    Texture.sprite (frameAt index anim.frames) atlas

                transformation =
                    case ( dir, anim.side ) of
                        ( West, East ) ->
                            Advanced.transform [ Advanced.scale -1 1 ]

                        ( East, West ) ->
                            Advanced.transform [ Advanced.scale -1 1 ]

                        _ ->
                            Advanced.transform [ Advanced.scale 1 1 ]
            in
            Canvas.texture [ transformation ] position frame

        Still frame ->
            Canvas.texture [] position (Texture.sprite frame atlas )


frameAt : Int -> ( Frame, List Frame ) -> Frame
frameAt index ( head, rest ) =
    case index of
        0 ->
            head

        _ ->
            List.drop (index - 1) rest
                |> List.head
                |> Maybe.withDefault head
