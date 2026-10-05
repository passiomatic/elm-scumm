module Test.Engine.HostEffects exposing (HostEffect, hostEffects)

import Zak.Internal.Runtime exposing (Effect(..), Value)


{-| One effect a game native queued, as a record a test can compare or
filter by name.
-}
type alias HostEffect =
    { name : String
    , args : List Value
    }


{-| The effects the game's own natives queued, leaving out any `Log`.
-}
hostEffects : List Effect -> List HostEffect
hostEffects effects =
    List.filterMap
        (\effect ->
            case effect of
                Effect name args ->
                    Just { name = name, args = args }

                Log _ _ ->
                    Nothing
        )
        effects
