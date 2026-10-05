module Test.Engine.ZakError exposing (dropErrorPosition, dropPosition)

import Zak exposing (Error(..), RuntimeError(..))


{-| `error` without the `WithPosition` it comes wrapped in, for a test
that checks *which* error a script raised, not where.
-}
dropPosition : RuntimeError -> RuntimeError
dropPosition error =
    case error of
        WithPosition _ inner ->
            dropPosition inner

        _ ->
            error


{-| `dropPosition`, for a whole `Zak.Error`.
-}
dropErrorPosition : Error -> Error
dropErrorPosition error =
    case error of
        RuntimeError runtimeError ->
            RuntimeError (dropPosition runtimeError)

        SyntaxError _ ->
            error
