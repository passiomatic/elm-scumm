module Test.Engine.HostEffects exposing (HostEffect, hostEffects)

import Zak exposing (Effect(..), Value, World)


{-| One effect a game native queued, as a record a test can compare or
filter by name.
-}
type alias HostEffect =
    { name : String
    , args : List Value
    }


{-| The effects the game's own natives queued in `world`, leaving out any
`Log`.
-}
hostEffects : World game -> List HostEffect
hostEffects world =
    Zak.takeEffects world
        |> Tuple.first
        |> List.filterMap
            (\effect ->
                case effect of
                    Effect name args ->
                        Just { name = name, args = args }

                    Log _ _ ->
                        Nothing
            )
