module Test.Engine.Calls exposing (call, callGlobal, queryGlobal, startGlobal)

{-| Calling the scripts' own functions from a test, which the engine never
does: it only calls the game's callbacks (`Engine.Callback`). An error is
logged, as `Callback.run` logs one, and the world is otherwise left as it
was.
-}

import Zak exposing (LogLevel(..), Value, World)


{-| Calls a Zak function, as a plain call: one that waits is an error.
-}
call : Value -> List Value -> World game -> World game
call function args world =
    case Zak.call function args world of
        Ok ( _, called ) ->
            called

        Err error ->
            Zak.log LogError (Zak.errorToString "" error) world


{-| `call` on a global function. A missing global is an error too.
-}
callGlobal : String -> List Value -> World game -> World game
callGlobal name args world =
    case Zak.getGlobal name world of
        Just function ->
            call function args world

        Nothing ->
            Zak.log LogError ("Undefined Zak global: " ++ name) world


{-| Starts a global function as a thread `owner` owns.
-}
startGlobal : Zak.ThreadOwner -> String -> List Value -> World game -> World game
startGlobal owner name args world =
    case Zak.getGlobal name world of
        Just function ->
            case Zak.startThread owner function args world of
                Ok ( _, started ) ->
                    started

                Err error ->
                    Zak.log LogError (Zak.errorToString "" error) world

        Nothing ->
            Zak.log LogError ("Undefined Zak global: " ++ name) world


{-| Calls a global function for its answer, with the world the call left.
-}
queryGlobal : String -> List Value -> World game -> Result String ( Value, World game )
queryGlobal name args world =
    case Zak.getGlobal name world of
        Just function ->
            Zak.call function args world
                |> Result.mapError (Zak.errorToString "")

        Nothing ->
            Err ("Undefined Zak global: " ++ name)
