module Game exposing (..)

import Canvas exposing (Point)

type alias ID =
    String

{-| A render or world change triggered by game logic.
-}
type Change = 
    ActorSay ID String
    | ActorWalkTo ID Point
    | ActorPickUp ID
    -- ActorEnter ID Room
    -- ActorExit ID Room
    -- | ActorStatUpdate ID a -> b
    -- OpenCurtains
    -- CloseCurtains

