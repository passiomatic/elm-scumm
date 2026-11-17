module Test.Engine.Sound exposing (suite)

import Dict
import Engine.Game exposing (Game)
import Engine.Natives.Sound as SoundNatives
import Engine.Sound as Sound exposing (Group(..), Sounds)
import Expect
import Test exposing (Test, describe, test)
import Test.Engine.DefineHelpersFixture as DefineHelpersFixture
import Time exposing (Posix)
import Zak exposing (Effect(..), LogLevel(..), Problem(..), Value(..), World)


suite : Test
suite =
    describe "Engine.Sound"
        [ describe "preloaded"
            [ test "lists the sounds shorter than 4 s" <|
                \_ ->
                    Dict.fromList [ ( "objects/misc/pickup.mp3", 0.5 ), ( "music/town-1.mp3", 14.4 ), ( "footsteps/normal-1.mp3", 0.41 ) ]
                        |> Sound.preloaded
                        |> Expect.equal [ "footsteps/normal-1.mp3", "objects/misc/pickup.mp3" ]
            ]
        , playingSuite
        , nativesSuite
        ]


{-| A 1 s coin and 10 s of music.
-}
lengths : Sound.Lengths
lengths =
    Dict.fromList [ ( coin, 1 ), ( music, 10 ) ]


coin : String
coin =
    "coin.mp3"


music : String
music =
    "music.mp3"


{-| `seconds` after an arbitrary start.
-}
at : Float -> Posix
at seconds =
    Time.millisToPosix (1000000 + round (seconds * 1000))


{-| Playing `path` once under `handle`, as `Sound.play` does.
-}
request : Sound.Handle -> String -> Sound.Request
request handle path =
    { handle = handle, sound = path, group = Effects, loop = False, fadeIn = 0, global = False, attachedTo = Nothing }


startWith : Sound.Request -> Float -> Sounds -> Sounds
startWith playRequest seconds sounds =
    Sound.play lengths playRequest (at seconds) sounds
        |> Result.withDefault sounds


start : Sound.Handle -> String -> Float -> Sounds -> Sounds
start handle path =
    startWith (request handle path)


startLoop : Sound.Handle -> String -> Float -> Sounds -> Sounds
startLoop handle path =
    startWith (request handle path |> (\r -> { r | loop = True }))


none : Sounds
none =
    Sound.init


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
                Sound.play lengths (request 1 "nothing.mp3") (at 0) none
                    |> Result.map (always ())
                    |> Expect.equal (Err "Unknown sound: nothing.mp3")
        , test "a sound played once ends with its file" <|
            \_ ->
                none
                    |> start 1 music 0
                    |> playingAt 1 [ 10.04, 10.05 ]
                    |> Expect.equal [ True, False ]
        , test "a loop plays until stopped" <|
            \_ ->
                none
                    |> startLoop 1 music 0
                    |> (\sounds -> ( Sound.isPlaying 1 (at 1000) sounds, Sound.isPlaying 1 (at 1000) (Sound.stop 1 sounds) ))
                    |> Expect.equal ( True, False )
        , test "stopping a handle that isn't playing changes nothing" <|
            \_ ->
                none
                    |> start 1 coin 0
                    |> Sound.stop 2
                    |> playingAt 1 [ 0.5 ]
                    |> Expect.equal [ True ]
        , test "stopLocal keeps the global sounds" <|
            \_ ->
                none
                    |> startLoop 1 music 0
                    |> startWith (request 2 music |> (\r -> { r | loop = True, global = True })) 0
                    |> Sound.stopLocal
                    |> (\sounds -> ( Sound.isPlaying 1 (at 1) sounds, Sound.isPlaying 2 (at 1) sounds ))
                    |> Expect.equal ( False, True )
        , test "prune drops the sounds that have ended" <|
            \_ ->
                none
                    |> start 1 coin 0
                    |> startLoop 2 music 0
                    |> Sound.prune (at 2)
                    |> Sound.files
                    |> Expect.equal [ "music.mp3" ]
        , describe "distanceVolume"
            [ test "full near the camera, silent far away, linear in between" <|
                \_ ->
                    [ 0, 0.25, 0.75, -0.75, 1.25, 3 ]
                        |> List.map Sound.distanceVolume
                        |> Expect.equal [ 1, 1, 0.5, 0.5, 0, 0 ]
            ]
        , describe "distancePan"
            [ test "centered on the camera, fully to one side half a screen away" <|
                \_ ->
                    [ 0, 0.25, -0.25, 0.5, -0.5, 2, -2 ]
                        |> List.map Sound.distancePan
                        |> Expect.equal [ 0, 0.5, -0.5, 1, -1, 1, -1 ]
            ]
        ]


{-| Runs `source` in a world with the `Sound` natives, the game having
`lengths`' sounds, at 0 s.
-}
runNatives : String -> Result Problem ( Value, World Game )
runNatives source =
    let
        game =
            DefineHelpersFixture.testGame

        world =
            Zak.init
                { game
                    | lastFrameTime = at 0
                    , soundLengths = lengths
                }
                SoundNatives.natives
    in
    Zak.run source world |> Result.mapError Zak.errorProblem


value : Result Problem ( Value, World Game ) -> Result Problem Value
value =
    Result.map Tuple.first


{-| The warnings logged (`Debug.log_warning`, `Zak.log`), or the error.
-}
warnings : Result Problem ( Value, World Game ) -> Result Problem (List String)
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


{-| Whether the game plays `handle`, at `seconds`.
-}
playsAt : Float -> Sound.Handle -> World Game -> Bool
playsAt seconds handle world =
    Sound.isPlaying handle (at seconds) (Zak.game world).sounds


nativesSuite : Test
nativesSuite =
    describe "natives (Engine.Natives.Sound)"
        [ test "every native sets up cleanly" <|
            \_ ->
                Zak.init DefineHelpersFixture.testGame SoundNatives.natives
                    |> Zak.takeEffects
                    |> Tuple.first
                    |> Expect.equal []
        , test "Sound.define returns the path" <|
            \_ ->
                runNatives "return Sound.define(\"coin.mp3\")"
                    |> value
                    |> Expect.equal (Ok (String "coin.mp3"))
        , test "Sound.define warns about a sound the game doesn't have, and returns it anyway" <|
            \_ ->
                let
                    result =
                        runNatives "return Sound.define(\"coni.mp3\")"
                in
                ( value result, warnings result )
                    |> Expect.equal ( Ok (String "coni.mp3"), Ok [ "Unknown sound: coni.mp3" ] )
        , test "each play hands out the next handle" <|
            \_ ->
                runNatives "let a = Sound.play(\"coin.mp3\")\nlet b = Sound.loop_global(\"coin.mp3\")\nreturn [a, b]"
                    |> Result.map (\( result, world ) -> Zak.items result world)
                    |> Expect.equal (Ok (Just [ Number 1, Number 2 ]))
        , test "play starts the sound in the game, and it reads as playing at once" <|
            \_ ->
                runNatives "let sid = Sound.play(\"coin.mp3\")\nreturn Sound.is_playing(sid)"
                    |> Result.map (\( playing, world ) -> ( playing, playsAt 0 1 world ))
                    |> Expect.equal (Ok ( Bool True, True ))
        , test "a sound the game doesn't have is a warning, and its handle isn't playing" <|
            \_ ->
                let
                    result =
                        runNatives "let sid = Sound.play(\"coni.mp3\")\nreturn Sound.is_playing(sid)"
                in
                ( value result, warnings result )
                    |> Expect.equal ( Ok (Bool False), Ok [ "Unknown sound: coni.mp3" ] )
        , test "play_at plays the sound at an actor the game has" <|
            \_ ->
                runNatives "Sound.play_at(\"coin.mp3\", { _id = 3000 })"
                    |> Result.map (Tuple.second >> playsAt 0 1)
                    |> Expect.equal (Ok True)
        , test "every loop native loops: a 1 s sound still plays 100 s later" <|
            \_ ->
                runNatives "Sound.loop(\"coin.mp3\")\nSound.loop_at(\"coin.mp3\", { _id = 3000 }, 0.5)\nSound.loop_music(\"coin.mp3\", 2)\nSound.loop_global(\"coin.mp3\")"
                    |> Result.map (\( _, world ) -> List.map (\handle -> playsAt 100 handle world) [ 1, 2, 3, 4 ])
                    |> Expect.equal (Ok [ True, True, True, True ])
        , test "music and loop_global survive leaving the scene; every other sound stops" <|
            \_ ->
                runNatives "Sound.play(\"coin.mp3\")\nSound.loop(\"coin.mp3\")\nSound.play_at(\"coin.mp3\", { _id = 3000 })\nSound.loop_at(\"coin.mp3\", { _id = 3000 })\nSound.play_music(\"coin.mp3\")\nSound.loop_music(\"coin.mp3\")\nSound.loop_global(\"coin.mp3\")"
                    |> Result.map
                        (\( _, world ) ->
                            Zak.updateGame (\g -> { g | sounds = Sound.stopLocal g.sounds }) world
                                |> (\left -> List.map (\handle -> playsAt 0.5 handle left) (List.range 1 7))
                        )
                    |> Expect.equal (Ok [ False, False, False, False, True, True, True ])
        , test "a fade-in is a number of seconds" <|
            \_ ->
                runNatives "Sound.loop(\"coin.mp3\", \"slow\")"
                    |> value
                    |> Expect.equal (Err (TypeError { expected = "a fade-in time in seconds", got = String "slow" }))
        , test "a sound played once takes no fade-in" <|
            \_ ->
                runNatives "Sound.play_at(\"coin.mp3\", { _id = 3000 }, 1)"
                    |> value
                    |> Expect.equal (Err (WrongArgCount { expected = 2, got = 3 }))
        , test "loop_at wants an actor" <|
            \_ ->
                runNatives "Sound.loop_at(\"coin.mp3\")"
                    |> value
                    |> Expect.equal (Err (WrongArgCount { expected = 3, got = 1 }))
        , test "play_at on an actor the game doesn't have is an error" <|
            \_ ->
                runNatives "Sound.play_at(\"coin.mp3\", { _id = 3999 })"
                    |> value
                    |> Expect.equal (Err (Problem "the game has no actor with id 3999"))
        , test "stop returns nil, so `sid = Sound.stop(sid)` clears a handle, and the handle stops playing at once" <|
            \_ ->
                runNatives "let sid = Sound.play(\"coin.mp3\")\nlet kept = sid\nsid = Sound.stop(sid)\nreturn [sid, Sound.is_playing(kept)]"
                    |> Result.map (\( result, world ) -> ( Zak.items result world, playsAt 0 1 world ))
                    |> Expect.equal (Ok ( Just [ Nil, Bool False ], False ))
        , test "a nil handle is ignored, and isn't playing" <|
            \_ ->
                runNatives "Sound.stop(nil)\nreturn Sound.is_playing(nil)"
                    |> value
                    |> Expect.equal (Ok (Bool False))
        , test "a handle that was never played isn't playing" <|
            \_ ->
                runNatives "return Sound.is_playing(7)"
                    |> value
                    |> Expect.equal (Ok (Bool False))
        , test "play wants a sound id" <|
            \_ ->
                runNatives "Sound.play(3)"
                    |> value
                    |> Expect.equal (Err (TypeError { expected = "a sound (from Sounds)", got = Number 3 }))
        , test "a sound that has ended isn't playing, as of the frame's time" <|
            \_ ->
                runNatives "return Sound.play(\"coin.mp3\")"
                    |> Result.andThen
                        (\( _, world ) ->
                            Zak.run "return Sound.is_playing(1)" (Zak.updateGame (\g -> { g | lastFrameTime = at 2 }) world)
                                |> Result.mapError Zak.errorProblem
                        )
                    |> value
                    |> Expect.equal (Ok (Bool False))
        ]
