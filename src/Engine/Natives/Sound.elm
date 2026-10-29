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
import Engine.Sound as Sound
import Zak exposing (LogLevel(..), Problem(..), Value(..), World)


natives : List ( String, Zak.Native Game )
natives =
    [ ( "Sound"
      , Zak.nativeTable
            [ ( "define", Zak.nativeFunction define )
            , ( "play", Zak.nativeFunction (playAs { group = Sound.Effects, loop = False, global = False, atActor = False }) )
            , ( "loop", Zak.nativeFunction (playAs { group = Sound.Effects, loop = True, global = False, atActor = False }) )
            , ( "play_at", Zak.nativeFunction (playAs { group = Sound.Effects, loop = False, global = False, atActor = True }) )
            , ( "loop_at", Zak.nativeFunction (playAs { group = Sound.Effects, loop = True, global = False, atActor = True }) )
            , ( "play_music", Zak.nativeFunction (playAs { group = Sound.Music, loop = False, global = True, atActor = False }) )
            , ( "loop_music", Zak.nativeFunction (playAs { group = Sound.Music, loop = True, global = True, atActor = False }) )
            , ( "loop_global", Zak.nativeFunction (playAs { group = Sound.Effects, loop = True, global = True, atActor = False }) )
            , ( "stop", Zak.nativeFunction stop )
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


{-| How each `Sound` native plays its sound, as TWP's own (`soundlib.cpp`):

  - `Sound.play(id)` and `Sound.loop(id[, fade_in])`, an effect
    (`playSound`, `loopSound`);
  - `Sound.play_at(id, actor)` and `Sound.loop_at(id, actor[, fade_in])`,
    an effect whose volume follows the actor's distance from the camera
    (`playObjectSound`, `loopObjectSound`). The actor must be one the
    game has;
  - `Sound.play_music(id)` and `Sound.loop_music(id[, fade_in])`, music
    (`playMusic`, `loopMusic`);
  - `Sound.loop_global(id[, fade_in])`, an effect that carries on across
    scenes, as DeloresDev's `playSound(id, GLOBAL)`: the ambience.

A loop plays its whole file over and over, faded in over `fade_in`
seconds if given (TWP's `fadeInTime`). Music and `loop_global` survive
leaving the scene; every other sound stops then.

-}
type alias Way =
    { group : Sound.Group
    , loop : Bool
    , global : Bool
    , atActor : Bool
    }


playAs : Way -> List Value -> World Game -> Result Problem ( Value, World Game )
playAs way args world =
    case args of
        (String path) :: rest ->
            actorArg way world rest
                |> Result.andThen
                    (\( attachedTo, afterActor ) ->
                        fadeInArg way afterActor
                            |> Result.map
                                (\fadeIn ->
                                    start
                                        { event = path
                                        , group = way.group
                                        , loop = way.loop
                                        , fadeIn = fadeIn
                                        , global = way.global
                                        , attachedTo = attachedTo
                                        }
                                        world
                                )
                    )
                |> Result.mapError (wrongCount way args)

        other :: _ ->
            Err (TypeError { expected = "a sound (from Sounds)", got = other })

        [] ->
            Err (wrongCount way args (WrongArgCount { expected = 0, got = 0 }))


{-| The actor a sound plays at, when the native takes one, and the
arguments after it.
-}
actorArg : Way -> World Game -> List Value -> Result Problem ( Maybe Int, List Value )
actorArg way world args =
    case ( way.atActor, args ) of
        ( True, actorValue :: rest ) ->
            Shared.gameActor world actorValue
                |> Result.map (\actor -> ( Just actor.id, rest ))

        ( True, [] ) ->
            Err (WrongArgCount { expected = 0, got = 0 })

        ( False, _ ) ->
            Ok ( Nothing, args )


{-| A loop's fade-in in seconds, if given: 0 for none.
-}
fadeInArg : Way -> List Value -> Result Problem Float
fadeInArg way args =
    case ( way.loop, args ) of
        ( _, [] ) ->
            Ok 0

        ( True, [ Number seconds ] ) ->
            Ok seconds

        ( True, [ other ] ) ->
            Err (TypeError { expected = "a fade-in time in seconds", got = other })

        _ ->
            Err (WrongArgCount { expected = 0, got = 0 })


{-| A wrong argument count, with the most arguments the native takes;
any other problem as it is.
-}
wrongCount : Way -> List Value -> Problem -> Problem
wrongCount way args problem =
    case problem of
        WrongArgCount _ ->
            WrongArgCount { expected = 1 + boolCount way.atActor + boolCount way.loop, got = List.length args }

        _ ->
            problem


boolCount : Bool -> Int
boolCount bool =
    if bool then
        1

    else
        0


{-| Starts `how.event` under the next handle, and gives the handle back. One
that can't start (an unknown event, no table) is logged, unless there's
no table, and its handle isn't playing, so a script waiting on it doesn't
wait forever.
-}
start : { event : String, group : Sound.Group, loop : Bool, fadeIn : Float, global : Bool, attachedTo : Maybe Int } -> World Game -> ( Value, World Game )
start how world =
    let
        game =
            Zak.game world

        ( handle, counted ) =
            Sound.nextHandle game.sounds

        request =
            { handle = handle
            , event = how.event
            , group = how.group
            , loop = how.loop
            , fadeIn = how.fadeIn
            , global = how.global
            , attachedTo = how.attachedTo
            }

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


{-| `Sound.stop(handle)` (DeloresDev's `stopSound`). A `nil` or ended
handle is ignored, and the native gives back `nil`, so
`sid = Sound.stop(sid)` clears a handle.
-}
stop : List Value -> World Game -> Result Problem ( Value, World Game )
stop args world =
    case args of
        [ Nil ] ->
            Ok ( Nil, world )

        [ Number handle ] ->
            Ok ( Nil, Zak.updateGame (\game -> { game | sounds = Sound.stop (round handle) game.sounds }) world )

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
