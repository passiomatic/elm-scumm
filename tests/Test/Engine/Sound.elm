module Test.Engine.Sound exposing (suite)

import Codec
import Dict
import Engine.Sound as Sound exposing (Group(..), SoundTable, Sounds)
import Expect
import Random
import Test exposing (Test, describe, test)
import Test.Engine.HostEffects exposing (hostEffects)
import Time exposing (Posix)
import Zak exposing (Effect(..), LogLevel(..), Problem(..), Value(..), World)


{-| A cut-down `Sounds.json`, in the converter's own shape: a looping
stereo music event (61 MB decoded, so loaded on first play), and a
one-shot effect with two mono variants (small, so loaded at boot).
-}
tableJson : String
tableJson =
    """
    { "sampleRate": 44100,
      "events": [
        { "path": "event:/music/town", "group": "music", "positional": false, "gain": 0.37,
          "variants": [
            { "file": "music/town.mp3", "channels": 2, "samples": 7621578, "duration": 172.824898,
              "loop": { "start": 0.0, "end": 172.824898 } } ] },
        { "path": "event:/objects/misc/drop_coin", "group": "effects", "positional": true, "gain": -9.5,
          "variants": [
            { "file": "objects/misc/drop_coin-1.mp3", "channels": 1, "samples": 30000, "duration": 0.680272, "loop": null },
            { "file": "objects/misc/drop_coin-2.mp3", "channels": 1, "samples": 31000, "duration": 0.702948, "loop": null } ] }
      ] }
    """


suite : Test
suite =
    describe "Engine.Sound"
        [ describe "codec"
            [ test "events are keyed by path, with their fields decoded" <|
                \_ ->
                    case Codec.decodeString Sound.codec tableJson of
                        Ok decoded ->
                            Sound.event "event:/music/town" decoded
                                |> Maybe.map (\e -> ( e.group, e.positional, List.map .loop e.variants ))
                                |> Expect.equal (Just ( Music, False, [ Just { start = 0.0, end = 172.824898 } ] ))

                        Err error ->
                            Expect.fail (Debug.toString error)
            , test "re-encoding gives back the same table" <|
                \_ ->
                    let
                        decoded =
                            Codec.decodeString Sound.codec tableJson
                    in
                    decoded
                        |> Result.andThen (Codec.encodeToString 0 Sound.codec >> Codec.decodeString Sound.codec)
                        |> Expect.equal decoded
            ]
        , describe "smallFiles"
            [ test "lists every variant of the small events only" <|
                \_ ->
                    Codec.decodeString Sound.codec tableJson
                        |> Result.map Sound.smallFiles
                        |> Expect.equal (Ok [ "objects/misc/drop_coin-1.mp3", "objects/misc/drop_coin-2.mp3" ])
            ]
        , playingSuite
        , nativesSuite
        ]


{-| A one-shot coin (1 s, two variants, positional) and a 10 s music
loop with loop points at 2 and 8 s.
-}
table : SoundTable
table =
    { sampleRate = 44100
    , events =
        Dict.fromList
            [ ( coin
              , { path = coin
                , group = Effects
                , positional = True
                , gain = 0
                , variants =
                    [ { file = "coin-1.mp3", channels = 1, samples = 44100, duration = 1, loop = Nothing }
                    , { file = "coin-2.mp3", channels = 1, samples = 44100, duration = 1, loop = Nothing }
                    ]
                }
              )
            , ( music
              , { path = music
                , group = Music
                , positional = False
                , gain = 0
                , variants = [ { file = "music.mp3", channels = 2, samples = 441000, duration = 10, loop = Just { start = 2, end = 8 } } ]
                }
              )
            ]
    }


coin : String
coin =
    "event:/coin"


music : String
music =
    "event:/music"


{-| `seconds` after an arbitrary start.
-}
at : Float -> Posix
at seconds =
    Time.millisToPosix (1000000 + round (seconds * 1000))


start : Sound.Handle -> String -> Float -> Sounds -> Sounds
start handle path seconds sounds =
    Sound.play table { handle = handle, event = path, global = False, attachedTo = Nothing } (at seconds) sounds
        |> Result.withDefault sounds


none : Sounds
none =
    Sound.init (Random.initialSeed 42)


{-| Whether `handle` plays at each of `times`.
-}
playingAt : Sound.Handle -> List Float -> Sounds -> List Bool
playingAt handle times sounds =
    List.map (\seconds -> Sound.isPlaying handle (at seconds) sounds) times


{-| Every sound ends 50 ms after its end in the file: `elm-audio` plays it
that late (`Sound.audioOffsetMs`). The tests below check each end there.
-}
playingSuite : Test
playingSuite =
    describe "playing"
        [ test "a one-shot plays for its duration, and elm-audio's 50 ms offset" <|
            \_ ->
                none
                    |> start 1 coin 0
                    |> playingAt 1 [ 0, 1.0, 1.049, 1.05 ]
                    |> Expect.equal [ True, True, True, False ]
        , test "an unknown event is an error" <|
            \_ ->
                Sound.play table { handle = 1, event = "event:/nothing", global = False, attachedTo = Nothing } (at 0) none
                    |> Result.map (always ())
                    |> Expect.equal (Err "Unknown sound event: event:/nothing")
        , test "a loop plays until stopped" <|
            \_ ->
                none
                    |> start 1 music 0
                    |> (\sounds -> ( Sound.isPlaying 1 (at 1000) sounds, Sound.isPlaying 1 (at 1000) (Sound.stop 1 sounds) ))
                    |> Expect.equal ( True, False )
        , test "stopping a handle that isn't playing changes nothing" <|
            \_ ->
                none
                    |> start 1 coin 0
                    |> Sound.stop 2
                    |> playingAt 1 [ 0.5 ]
                    |> Expect.equal [ True ]
        , test "a loop finished in its first pass plays out the rest of the file" <|
            \_ ->
                -- At 5 s it's 5 s in: 5 s are left, to the end of the file.
                none
                    |> start 1 music 0
                    |> Sound.finish 1 (at 5)
                    |> playingAt 1 [ 10.04, 10.05 ]
                    |> Expect.equal [ True, False ]
        , test "a loop finished after wrapping plays out from where it wrapped to" <|
            \_ ->
                -- At 9 s it has wrapped once (8 -> 2) and is 3 s in: 7 s left.
                none
                    |> start 1 music 0
                    |> Sound.finish 1 (at 9)
                    |> playingAt 1 [ 16.04, 16.05 ]
                    |> Expect.equal [ True, False ]
        , test "finishing a one-shot changes nothing" <|
            \_ ->
                none
                    |> start 1 coin 0
                    |> Sound.finish 1 (at 0.5)
                    |> playingAt 1 [ 1.04, 1.05 ]
                    |> Expect.equal [ True, False ]
        , test "a paused sound keeps its place, and ends later by the pause" <|
            \_ ->
                none
                    |> start 1 coin 0
                    |> Sound.pauseGroup Effects True (at 0.4)
                    |> Sound.pauseGroup Effects False (at 10.4)
                    |> playingAt 1 [ 5, 11.04, 11.05 ]
                    |> Expect.equal [ True, True, False ]
        , test "pausing a group leaves the others playing" <|
            \_ ->
                none
                    |> start 1 coin 0
                    |> start 2 music 0
                    |> Sound.pauseGroup Music True (at 0.5)
                    |> playingAt 1 [ 1.05 ]
                    |> Expect.equal [ False ]
        , test "a sound started into a paused group waits for it" <|
            \_ ->
                none
                    |> Sound.pauseGroup Effects True (at 0)
                    |> start 1 coin 1
                    |> Sound.pauseGroup Effects False (at 20)
                    |> playingAt 1 [ 21.04, 21.05 ]
                    |> Expect.equal [ True, False ]
        , test "a loop finished while paused plays out once resumed" <|
            \_ ->
                -- Paused 3 s in, resumed at 100: 7 s left.
                none
                    |> start 1 music 0
                    |> Sound.pauseGroup Music True (at 3)
                    |> Sound.finish 1 (at 50)
                    |> Sound.pauseGroup Music False (at 100)
                    |> playingAt 1 [ 107.04, 107.05 ]
                    |> Expect.equal [ True, False ]
        , test "stopLocal keeps the global sounds" <|
            \_ ->
                none
                    |> start 1 music 0
                    |> (\sounds -> Sound.play table { handle = 2, event = music, global = True, attachedTo = Nothing } (at 0) sounds |> Result.withDefault sounds)
                    |> Sound.stopLocal
                    |> (\sounds -> ( Sound.isPlaying 1 (at 1) sounds, Sound.isPlaying 2 (at 1) sounds ))
                    |> Expect.equal ( False, True )
        , test "prune drops the sounds that have ended" <|
            \_ ->
                none
                    |> start 1 coin 0
                    |> start 2 music 0
                    |> Sound.prune (at 2)
                    |> Sound.files
                    |> Expect.equal [ "music.mp3" ]
        , test "variants are picked by the seed: the same seed, the same picks" <|
            \_ ->
                let
                    picks seed =
                        List.range 1 6
                            |> List.foldl (\handle -> start handle coin 0) (Sound.init (Random.initialSeed seed))
                            |> Sound.files
                in
                ( picks 7 == picks 7, List.member "coin-1.mp3" (picks 7) && List.member "coin-2.mp3" (picks 7) )
                    |> Expect.equal ( True, True )
        , describe "distanceVolume"
            [ test "full near the camera, silent far away, linear in between" <|
                \_ ->
                    [ 0, 0.25, 0.75, -0.75, 1.25, 3 ]
                        |> List.map Sound.distanceVolume
                        |> Expect.equal [ 1, 1, 0.5, 0.5, 0, 0 ]
            ]
        ]


{-| Runs `source` in a world with the `Sound` natives, `_sound_events`
seeded from `table` when `seeded`.
-}
runNatives : Bool -> String -> Result Problem ( Value, World () )
runNatives seeded source =
    let
        world =
            Zak.init () Sound.natives
                |> (if seeded then
                        Sound.seedEvents table

                    else
                        identity
                   )
    in
    Zak.run source world |> Result.mapError Zak.errorProblem


value : Result Problem ( Value, World () ) -> Result Problem Value
value =
    Result.map Tuple.first


{-| The warnings the script logged (`Debug.log_warning`), or its error.
-}
warnings : Result Problem ( Value, World () ) -> Result Problem (List String)
warnings =
    Result.map
        (Tuple.second
            >> Zak.takeEffects
            >> Tuple.first
            >> List.filterMap
                (\effect ->
                    case effect of
                        Log LogWarning message ->
                            Just message

                        _ ->
                            Nothing
                )
        )


{-| The handles in `_sounds_playing`, the keys scripts read
`Sound.is_playing` from.
-}
playingHandles : World () -> List String
playingHandles world =
    Zak.getGlobal "_sounds_playing" world
        |> Maybe.andThen (\playing -> Zak.fields playing world)
        |> Maybe.map Dict.keys
        |> Maybe.withDefault []


nativesSuite : Test
nativesSuite =
    describe "natives"
        [ test "every native sets up cleanly" <|
            \_ ->
                -- A native expression that fails is left undefined, and
                -- only logged (`Zak.init`).
                Zak.init () Sound.natives
                    |> Zak.takeEffects
                    |> Tuple.first
                    |> Expect.equal []
        , test "Sound.define returns the path" <|
            \_ ->
                runNatives True "return Sound.define(\"event:/coin\")"
                    |> value
                    |> Expect.equal (Ok (String "event:/coin"))
        , test "Sound.define warns about a path the table doesn't have, and returns it anyway" <|
            \_ ->
                let
                    result =
                        runNatives True "return Sound.define(\"event:/coni\")"
                in
                ( value result, warnings result )
                    |> Expect.equal ( Ok (String "event:/coni"), Ok [ "Unknown sound event: event:/coni" ] )
        , test "without a table, Sound.define accepts anything" <|
            \_ ->
                runNatives False "return Sound.define(\"event:/anything\")"
                    |> warnings
                    |> Expect.equal (Ok [])
        , test "each play hands out the next handle" <|
            \_ ->
                runNatives True "let a = Sound.play(\"event:/coin\")\nlet b = Sound.play_global(\"event:/coin\")\nreturn [a, b]"
                    |> Result.map (\( result, world ) -> Zak.items result world)
                    |> Expect.equal (Ok (Just [ Number 1, Number 2 ]))
        , test "play queues the sound, and it reads as playing at once" <|
            \_ ->
                case runNatives True "let sid = Sound.play_global(\"event:/coin\")\nreturn Sound.is_playing(sid)" of
                    Ok ( playing, world ) ->
                        ( playing, hostEffects world )
                            |> Expect.equal ( Bool True, [ { name = "sound_play", args = [ Number 1, String "event:/coin", Bool True, Nil ] } ] )

                    Err problem ->
                        Expect.fail (Debug.toString problem)
        , test "play_at attaches the sound to the actor" <|
            \_ ->
                runNatives True "Sound.play_at(\"event:/coin\", { _id = 1000 })"
                    |> Result.map (Tuple.second >> hostEffects >> List.map .args)
                    |> Expect.equal (Ok [ [ Number 1, String "event:/coin", Bool False, Number 1000 ] ])
        , test "stop returns nil, so `sid = Sound.stop(sid)` clears a handle, and the handle stops playing" <|
            \_ ->
                runNatives True "let sid = Sound.play(\"event:/coin\")\nlet kept = sid\nsid = Sound.stop(sid)\nreturn [sid, Sound.is_playing(kept)]"
                    |> Result.map (\( result, world ) -> Zak.items result world)
                    |> Expect.equal (Ok (Just [ Nil, Bool False ]))
        , test "a nil handle is ignored, and isn't playing" <|
            \_ ->
                runNatives True "Sound.stop(nil)\nSound.finish(nil)\nreturn Sound.is_playing(nil)"
                    |> Result.map (\( playing, world ) -> ( playing, hostEffects world ))
                    |> Expect.equal (Ok ( Bool False, [] ))
        , test "finish leaves the handle playing" <|
            \_ ->
                runNatives True "let sid = Sound.play(\"event:/music\")\nSound.finish(sid)\nreturn Sound.is_playing(sid)"
                    |> value
                    |> Expect.equal (Ok (Bool True))
        , test "a handle that was never played isn't playing" <|
            \_ ->
                runNatives True "return Sound.is_playing(7)"
                    |> value
                    |> Expect.equal (Ok (Bool False))
        , test "play wants a sound id" <|
            \_ ->
                runNatives True "Sound.play(3)"
                    |> value
                    |> Expect.equal (Err (TypeError { expected = "a sound (from Sounds)", got = Number 3 }))
        , test "the engine removes a handle once its sound has ended" <|
            \_ ->
                case runNatives True "return Sound.play(\"event:/coin\")" of
                    Ok ( _, world ) ->
                        let
                            synced =
                                Sound.syncPlaying (Sound.prune (at 2) (start 1 coin 0 none)) [] world
                        in
                        ( Zak.run "return Sound.is_playing(1)" synced |> Result.map Tuple.first, playingHandles synced )
                            |> Expect.equal ( Ok (Bool False), [] )

                    Err problem ->
                        Expect.fail (Debug.toString problem)
        , test "stop removes the handle at once" <|
            \_ ->
                runNatives True "let sid = Sound.play(\"event:/coin\")\nSound.stop(sid)"
                    |> Result.map (Tuple.second >> playingHandles)
                    |> Expect.equal (Ok [])
        , describe "syncPlaying keeps a handle only while its sound plays, or its play is queued"
            [ test "a sound still playing keeps its handle" <|
                \_ ->
                    runNatives True "Sound.play(\"event:/coin\")"
                        |> Result.map (Tuple.second >> Sound.syncPlaying (start 1 coin 0 none) [] >> playingHandles)
                        |> Expect.equal (Ok [ "1" ])
            , test "a play still queued keeps its handle: this frame's Sound.play, not in Sounds yet" <|
                \_ ->
                    runNatives True "Sound.play(\"event:/coin\")"
                        |> Result.map (Tuple.second >> Sound.syncPlaying none [ 1 ] >> playingHandles)
                        |> Expect.equal (Ok [ "1" ])
            , test "a handle neither playing nor queued is removed: started and stopped in one frame, or dropped from the queue" <|
                \_ ->
                    runNatives True "Sound.play(\"event:/coin\")"
                        |> Result.map (Tuple.second >> Sound.syncPlaying none [] >> playingHandles)
                        |> Expect.equal (Ok [])
            , test "only the ended sounds go, the others stay" <|
                \_ ->
                    runNatives True "Sound.play(\"event:/coin\")\nSound.play(\"event:/coin\")\nSound.play(\"event:/coin\")"
                        |> Result.map (Tuple.second >> Sound.syncPlaying (start 2 coin 0 none) [ 3 ] >> playingHandles)
                        |> Expect.equal (Ok [ "2", "3" ])
            ]
        ]
