module Engine.Helpers exposing (nonEmpty)

{-| What's left of the engine's shared helpers.
-}


{-| `Nothing` for an empty list -- pairs with `Codec.optionalField` so an
empty list and an absent JSON key decode/encode the same way, rather than
writing e.g. `"frames": []` explicitly. Shared by `Engine.Animation` and
`Engine.Scene`, both of which decode several fields with this exact
"absent means empty, not an error" shape.
-}
nonEmpty : (a -> List b) -> a -> Maybe (List b)
nonEmpty get value =
    case get value of
        [] ->
            Nothing

        list ->
            Just list
