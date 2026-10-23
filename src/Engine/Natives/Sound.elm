module Engine.Natives.Sound exposing (natives)

{-| The `Sound` namespace, as TWP's `soundlib.cpp`: playing, stopping and
asking about sounds, on what the game plays (`Game.sounds`), from its
table (`Game.soundTable`). See `design/Sounds.md`.

A sound starts at the frame's time (`Game.lastFrameTime`). Without a
table, nothing plays and nothing is warned about: the game already said
it has none when it loaded.

-}

import Engine.Game as Game exposing (Game)
import Engine.Natives.Shared as Shared
import Engine.Sound as Sound exposing (Handle)
import Zak exposing (LogLevel(..), Problem(..), Value(..), World)


natives : List ( String, Zak.Native Game )
natives =
    [ ( "Sound"
      , Zak.nativeTable
            [ ( "define", Zak.nativeFunction define )
            , ( "play", Zak.nativeFunction (play False) )
            , ( "play_global", Zak.nativeFunction (play True) )
            , ( "play_at", Zak.nativeFunction playAt )
            , ( "stop", Zak.nativeFunction (onHandle (\handle game -> Sound.stop handle game.sounds)) )
            , ( "finish", Zak.nativeFunction (onHandle (\handle game -> Sound.finish handle game.lastFrameTime game.sounds)) )
            , ( "is_playing", Zak.nativeFunction isPlaying )
            ]
      )
    ]


{-| `Sound.define(path)` (DeloresDev's `defineSound`): the path itself,
after a warning if the table doesn't have it. Only a warning, like
`_check_verbs`: a mistyped sound is silent, it doesn't stop the boot.
-}
define : List Value -> World Game -> Result Problem ( Value, World Game )
define args world =
    case args of
        [ String path ] ->
            case (Zak.game world).soundTable of
                Just table ->
                    if Sound.event path table == Nothing then
                        Ok ( String path, Zak.log LogWarning ("Unknown sound event: " ++ path) world )

                    else
                        Ok ( String path, world )

                Nothing ->
                    Ok ( String path, world )

        [ other ] ->
            Err (TypeError { expected = "a sound event path", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Sound.play(id)` and `Sound.play_global(id)` (DeloresDev's
`playSound(id[, GLOBAL])`): a local sound stops when the scene is left.
-}
play : Bool -> List Value -> World Game -> Result Problem ( Value, World Game )
play global args world =
    case args of
        [ String path ] ->
            Ok (start path global Nothing world)

        [ other ] ->
            Err (TypeError { expected = "a sound (from Sounds)", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Sound.play_at(id, actor)` (DeloresDev's `playSoundAt`): a local
sound whose volume follows the actor's distance from the camera, if the
event is positional. The actor must be one the game has.
-}
playAt : List Value -> World Game -> Result Problem ( Value, World Game )
playAt args world =
    case args of
        [ String path, actorValue ] ->
            Shared.gameActor world actorValue
                |> Result.map (\actor -> start path False (Just actor.id) world)

        [ other, _ ] ->
            Err (TypeError { expected = "a sound (from Sounds)", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| Starts `path` under the next handle, and gives the handle back. One
that can't start (an unknown event, no table) is logged, unless there's
no table, and its handle isn't playing, so a script waiting on it doesn't
wait forever.
-}
start : String -> Bool -> Maybe Int -> World Game -> ( Value, World Game )
start path global attachedTo world =
    let
        game =
            Zak.game world

        ( handle, counted ) =
            Sound.nextHandle game.sounds

        request =
            { handle = handle, event = path, global = global, attachedTo = attachedTo }

        withSounds sounds =
            Zak.updateGame (\g -> { g | sounds = sounds }) world
    in
    ( Number (toFloat handle)
    , case game.soundTable of
        Just table ->
            case Sound.play table request game.lastFrameTime counted of
                Ok sounds ->
                    withSounds sounds

                Err message ->
                    withSounds counted |> Zak.log LogWarning message

        Nothing ->
            withSounds counted
    )


{-| `Sound.stop(handle)` (DeloresDev's `stopSound`) and
`Sound.finish(handle)` (DeloresDev's `soundParam(uid, "done", YES)`, a
loop playing out its current pass and its tail): one handle, what plays
changed by `f`. A `nil` or ended handle is ignored, and the native gives
back `nil`, so `sid = Sound.stop(sid)` clears a handle.
-}
onHandle : (Handle -> Game -> Sound.Sounds) -> List Value -> World Game -> Result Problem ( Value, World Game )
onHandle f args world =
    case args of
        [ Nil ] ->
            Ok ( Nil, world )

        [ Number handle ] ->
            Ok ( Nil, Zak.updateGame (\game -> { game | sounds = f (round handle) game }) world )

        [ other ] ->
            Err (TypeError { expected = "a sound handle (from Sound.play)", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Sound.is_playing(handle)` (DeloresDev's `isSoundPlaying`), at the
frame's time: `true` right after `Sound.play`, `false` right after
`Sound.stop`, and for `nil`.
-}
isPlaying : List Value -> World Game -> Result Problem ( Value, World Game )
isPlaying args world =
    case args of
        [ Nil ] ->
            Ok ( Bool False, world )

        [ Number handle ] ->
            let
                game =
                    Zak.game world
            in
            Ok ( Bool (Sound.isPlaying (round handle) game.lastFrameTime game.sounds), world )

        [ other ] ->
            Err (TypeError { expected = "a sound handle (from Sound.play)", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })
