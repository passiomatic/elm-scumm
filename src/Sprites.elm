module Sprites exposing (..)

{-| Sprites for game scene and entities.
-}

import Actor exposing (Direction(..))
-- import Env
-- import Playground exposing (Shape, Time)
-- import Playground.Extra exposing (sprite)

-- entitiesSheet =
--     Env.baseUrl ++ "/assets/atlas/entities.png"


type alias SpriteAnimation =
    { frameDuration : Int
    , frameCount : Int
    , offset : ( Float, Float )
    , side : Direction -- Side the sprite is drawn
    }


-- HERO

heroRun : Direction -> Time -> Shape
heroRun dir time =
    spriteFrame dir
        time
        { frameDuration = 110
        , frameCount = 6
        , offset = ( 0, 3 )
        , side = East
        }
        heroRunFrames



heroJump : Direction -> Shape
heroJump =
    heroJump_ 0


heroFall : Direction -> Shape
heroFall =
    heroJump_ 1


heroJump_ : Int -> Direction -> Shape
heroJump_ index dir =
    frame index heroJumpFrames
        |> Playground.move 0 3
        |> (case dir of
                West ->
                    Playground.flipX

                _ ->
                    identity
           )


heroHitFrames =
    ( sprite entities { xmin = 70, xmax = 102, ymin = 87, ymax = 118 }
    , [ sprite entities { xmin = 105, xmax = 137, ymin = 87, ymax = 118 }
      ]
    )


heroIdleFrames =
    ( sprite entities { xmin = 140, xmax = 172, ymin = 87, ymax = 118 }
    , [ sprite entities { xmin = 175, xmax = 207, ymin = 87, ymax = 118 }
      , sprite entities { xmin = 210, xmax = 242, ymin = 87, ymax = 118 }
      , sprite entities { xmin = 0, xmax = 32, ymin = 121, ymax = 152 }
      ]
    )


heroJumpFrames =
    ( sprite entities { xmin = 35, xmax = 67, ymin = 121, ymax = 152 }
    , [ sprite entities { xmin = 70, xmax = 102, ymin = 121, ymax = 152 }
      ]
    )


heroRunFrames =
    ( sprite entities { xmin = 105, xmax = 137, ymin = 121, ymax = 152 }
    , [ sprite entities { xmin = 140, xmax = 172, ymin = 121, ymax = 152 }
      , sprite entities { xmin = 175, xmax = 207, ymin = 121, ymax = 152 }
      , sprite entities { xmin = 210, xmax = 242, ymin = 121, ymax = 152 }
      , sprite entities { xmin = 0, xmax = 32, ymin = 155, ymax = 186 }
      , sprite entities { xmin = 35, xmax = 67, ymin = 155, ymax = 186 }
      ]
    )


-- HELPERS


spriteFrame : Direction -> Time -> SpriteAnimation -> ( Shape, List Shape ) -> Shape
spriteFrame dir time anim frames =
    let
        ( x, y ) =
            anim.offset

        index =
            modBy anim.frameCount (time.now // anim.frameDuration)
    in
    frameAt index frames
        |> Playground.move x y
        |> (case ( dir, anim.side ) of
                ( West, East ) ->
                    Playground.flipX

                ( East, West ) ->
                    Playground.flipX

                _ ->
                    identity
           )


frameAt : Int -> ( a, List a ) -> a
frameAt index ( head, rest ) =
    case index of
        0 ->
            head

        _ ->
            List.drop (index - 1) rest
                |> List.head
                |> Maybe.withDefault head
