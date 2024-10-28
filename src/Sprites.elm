module Sprites exposing (..)

{-| Game sprites.
-}

import Direction exposing (Direction(..))
import Canvas exposing (Point, Renderable)
import Canvas.Settings as Settings exposing (Setting)
import Canvas.Settings.Advanced as Advanced
import Canvas.Texture as Texture exposing (Texture)


type alias Sprite =
    { x : Float
    , width : Float
    , y : Float
    , height : Float
    }


type alias SpriteAnimation =
    { frames : ( Sprite, List Sprite )
    , frameDuration : Int
    , frameCount : Int
    , offset : Point
    , side : Direction -- Side the sprite is drawn
    }



-- HERO


-- heroWalk : Direction -> Int -> Point -> Texture -> Renderable
-- heroWalk dir time position atlas =
--     renderFrame dir
--         time
--         position        
--         { frameDuration = 110
--         , frameCount = 6
--         , offset = ( 0, 3 )
--         , side = East
--         , frames = heroWalkFrames
--         }
--         atlas

heroWalk : SpriteAnimation
heroWalk =
    { frameDuration = 110
    , frameCount = 6
    , offset = ( 0, 3 )
    , side = East
    , frames = heroWalkFrames
    }


heroWalkFrames : ( Sprite, List Sprite )
heroWalkFrames =
    ( { x = 0, width = 142, y = 0, height = 259 }
    , [ { x = 0, width = 142, y = 260, height = 519 }
      , { x = 0, width = 142, y = 520, height = 779 }
      , { x = 0, width = 142, y = 780, height = 1039 }
      , { x = 0, width = 142, y = 1040, height = 1299 }
      , { x = 0, width = 142, y = 1300, height = 1559 }
      ]
    )


-- HELPERS

renderFrame : Direction -> Int -> Point -> SpriteAnimation -> Texture -> Renderable
renderFrame dir time position anim atlas =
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


frameAt : Int -> ( Sprite, List Sprite ) -> Sprite
frameAt index ( head, rest ) =
    case index of
        0 ->
            head

        _ ->
            List.drop (index - 1) rest
                |> List.head
                |> Maybe.withDefault head
