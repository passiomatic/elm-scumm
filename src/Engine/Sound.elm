module Engine.Sound exposing
    ( Group(..)
    , Handle
    , Lengths
    , Request
    , Sounds
    , defaultMusicVolume
    , distancePan
    , distanceVolume
    , files
    , init
    , isPlaying
    , mixVolume
    , nextHandle
    , play
    , preloaded
    , prune
    , setMixVolume
    , stop
    , stopLocal
    , toAudio
    )

{-| The game's sounds, and the ones playing.

A sound is one MP3 under the game's `Sounds/`, named by its path there
(`"objects/doors/door_open.mp3"`), as TWP's `defineSound("DoorOpen.wav")`
names a file. Delores's are baked from DeloresDev's FMOD project by
`scripts/convert_sounds.py`; where FMOD picked among variants, each is its
own file, and the script picks one (`Random.pick`), as TWP's scripts do
(`randomfrom`). Their lengths come with the game (`Manifest.sounds`).

Scripts reach it through the `Sound` natives (`Engine.Natives.Sound`).

`Sounds` is what's playing, as data: which file, since when, and how the
script played it, as TWP's natives do: looping or not, as music or an
effect, at an actor or not. Whether a sound is still playing is worked
out from that and the file's length, never asked of the browser, so the
game's timing (`breakwhilesound`) doesn't depend on a file having
loaded, and tests can check it. `toAudio` turns it into what `elm-audio`
plays.

Known limit: a loop whose file loads after its first pass would have
ended starts past it, not wrapped back into it: `elm-audio` catches a
late sound up by its start time without looping.

See `design/Sounds.md`.

-}

import Audio exposing (Audio)
import Dict exposing (Dict)
import Duration
import Engine.Actor exposing (ActorId)
import Time exposing (Posix)


{-| A sound shorter than this, in seconds, loads at boot; a longer one
the first time it's played (`design/Sounds.md`, "Loading"). Delores's
137 short ones take 26 MB decoded.
-}
preloadUnder : Float
preloadUnder =
    4


{-| Positional volume, as in TWP (`engines/twp/audio.cpp`,
`AudioSystem::updateVolume`): full within a quarter of the screen's width
from the camera, fading linearly to silence at 1.25 widths.
-}
fullVolumeWithin : Float
fullVolumeWithin =
    0.25


silentBeyond : Float
silentBeyond =
    1.25


{-| Positional pan, as in TWP (the same `updateVolume`): fully to one side
half a screen's width from the camera, centered on it.
-}
fullPanAt : Float
fullPanAt =
    0.5


{-| The music's mix volume to start with: at full volume the music
covers everything else (decided 2026-10-14). The FMOD project leaves the
music bus at 0 dB, and DeloresDev's own default is inside its engine. The
player changes it in the options dialog (`Engine.Ui.Options`).
-}
defaultMusicVolume : Float
defaultMusicVolume =
    0.1


{-| How much later than its start time `elm-audio` plays every sound, in
milliseconds: its `withAudioOffset` schedules them all this far ahead, so
none starts in the past and loses its start. Its stop takes effect at
once, though, so a sound is kept this much past its end (`stillPlaying`):
dropped any sooner, a short one (a 30 ms footstep) would be stopped
before it was heard, and every other would lose its tail.
-}
audioOffsetMs : Int
audioOffsetMs =
    50


{-| Every sound the game has, by its path under `Sounds/`, with its
length in seconds: `Manifest.sounds`.
-}
type alias Lengths =
    Dict String Float


{-| What a sound plays as, each with its own mix volume, as TWP's sound
categories (`musicMixVolume`, `soundMixVolume`).
-}
type Group
    = Music
    | Effects


{-| The sounds short enough to load at boot.
-}
preloaded : Lengths -> List String
preloaded lengths =
    Dict.keys (Dict.filter (\_ seconds -> seconds < preloadUnder) lengths)



-- PLAYING


{-| What's playing, and each group's mix volume, the player's settings.
-}
type Sounds
    = Sounds
        { playing : Dict Handle Playing
        , mix : { music : Float, effects : Float }

        -- The next handle `nextHandle` gives.
        , next : Handle
        }


{-| A playing sound's id, from `nextHandle`: a script's `Sound.play`
returns it.
-}
type alias Handle =
    Int


{-| How a script plays `sound` under `handle`, as TWP's natives tell it:
`playSound`, `loopSound`, `playMusic`… A `loop` plays the whole file
over and over, and fades in over `fadeIn` seconds (0 for none). A
`global` sound survives `stopLocal` (DeloresDev's `GLOBAL` flag). One
`attachedTo` an actor follows its distance from the camera, in volume and
pan, as TWP's `playObjectSound`.
-}
type alias Request =
    { handle : Handle
    , sound : String
    , group : Group
    , loop : Bool
    , fadeIn : Float
    , global : Bool
    , attachedTo : Maybe ActorId
    }


type alias Playing =
    { sound : String
    , length : Float
    , group : Group
    , loop : Bool
    , fadeIn : Float
    , global : Bool
    , attachedTo : Maybe ActorId
    , since : Posix
    }


init : Sounds
init =
    Sounds
        { playing = Dict.empty
        , mix = { music = defaultMusicVolume, effects = 1 }
        , next = 1
        }


{-| A new handle: for a script's `Sound.play`, and for a sound the engine
plays itself (an interface beep), so the two never share one.
-}
nextHandle : Sounds -> ( Handle, Sounds )
nextHandle (Sounds sounds) =
    ( sounds.next, Sounds { sounds | next = sounds.next + 1 } )


{-| Starts the request's `sound` under its `handle`, replacing whatever
`handle` was playing. An error for a sound the game doesn't have.
-}
play : Lengths -> Request -> Posix -> Sounds -> Result String Sounds
play lengths request now (Sounds sounds) =
    case Dict.get request.sound lengths of
        Nothing ->
            Err ("Unknown sound: " ++ request.sound)

        Just length ->
            let
                playing =
                    { sound = request.sound
                    , length = length
                    , group = request.group
                    , loop = request.loop
                    , fadeIn = request.fadeIn
                    , global = request.global
                    , attachedTo = request.attachedTo
                    , since = now
                    }
            in
            Ok (Sounds { sounds | playing = Dict.insert request.handle playing sounds.playing })


{-| Stops a sound at once. A handle that isn't playing is ignored.
-}
stop : Handle -> Sounds -> Sounds
stop handle (Sounds sounds) =
    Sounds { sounds | playing = Dict.remove handle sounds.playing }


{-| A group's mix volume, the player's setting (`soundMixVolume`).
-}
setMixVolume : Group -> Float -> Sounds -> Sounds
setMixVolume group volume (Sounds sounds) =
    let
        mix =
            sounds.mix
    in
    Sounds
        { sounds
            | mix =
                case group of
                    Music ->
                        { mix | music = max 0 volume }

                    Effects ->
                        { mix | effects = max 0 volume }
        }


mixVolume : Group -> Sounds -> Float
mixVolume group (Sounds sounds) =
    case group of
        Music ->
            sounds.mix.music

        Effects ->
            sounds.mix.effects


{-| Stops every sound not started as global (`stopLocalSounds`), as
leaving a scene does.
-}
stopLocal : Sounds -> Sounds
stopLocal =
    keep .global


keep : (Playing -> Bool) -> Sounds -> Sounds
keep f (Sounds sounds) =
    Sounds { sounds | playing = Dict.filter (\_ sound -> f sound) sounds.playing }


{-| Whether `handle` is still playing at `now`: started, not stopped, and
not past its end, as heard (`stillPlaying`).
-}
isPlaying : Handle -> Posix -> Sounds -> Bool
isPlaying handle now (Sounds sounds) =
    case Dict.get handle sounds.playing of
        Just sound ->
            stillPlaying now sound

        Nothing ->
            False


{-| Drops the sounds that have ended by `now`, `elm-audio`'s offset
included (`audioOffsetMs`).
-}
prune : Posix -> Sounds -> Sounds
prune now =
    keep (stillPlaying now)


{-| Whether `sound` is still heard at `now`: it ends `audioOffsetMs`
after `endsAt`, as `elm-audio` plays it that much late.
-}
stillPlaying : Posix -> Playing -> Bool
stillPlaying now sound =
    case endsAt sound of
        Just ends ->
            Time.posixToMillis now < Time.posixToMillis ends + audioOffsetMs

        Nothing ->
            True


{-| When a sound ends: `Nothing` while it loops.
-}
endsAt : Playing -> Maybe Posix
endsAt sound =
    if sound.loop then
        Nothing

    else
        Just (addSeconds sound.length sound.since)


addSeconds : Float -> Posix -> Posix
addSeconds seconds time =
    Time.millisToPosix (Time.posixToMillis time + round (seconds * 1000))


{-| Every file the playing sounds need: what has to be loaded for them to
be heard.
-}
files : Sounds -> List String
files (Sounds sounds) =
    Dict.values sounds.playing |> List.map .sound


{-| A positional sound's volume at `distance` from the camera, in screen
widths.
-}
distanceVolume : Float -> Float
distanceVolume distance =
    clamp 0 1 ((silentBeyond - abs distance) / (silentBeyond - fullVolumeWithin))


{-| A positional sound's pan at `distance` from the camera, in screen
widths, negative to the left: from -1, fully left, to 1, fully right.
-}
distancePan : Float -> Float
distancePan distance =
    clamp -1 1 (distance / fullPanAt)


{-| What `elm-audio` plays: every sound whose file has loaded (`source`),
at its group's mix volume × its distance, panned by its distance, faded
in over its `fadeIn`. `distance` is an actor's distance from the camera
in screen widths, negative to the left, `Nothing` if it isn't in the
current scene: a sound attached to it is then silent, but keeps playing.
-}
toAudio : { source : String -> Maybe Audio.Source, distance : ActorId -> Maybe Float } -> Sounds -> Audio
toAudio { source, distance } (Sounds sounds) =
    Dict.values sounds.playing
        |> List.filterMap
            (\sound ->
                source sound.sound
                    |> Maybe.map
                        (\audioSource ->
                            Audio.audioWithConfig
                                { loop =
                                    if sound.loop then
                                        -- To the file's length, not the
                                        -- decoded file's, which may have
                                        -- the MP3's padding past it.
                                        Just { loopStart = Duration.seconds 0, loopEnd = Duration.seconds sound.length }

                                    else
                                        Nothing
                                , playbackRate = 1
                                , startAt = Duration.seconds 0
                                }
                                audioSource
                                sound.since
                                |> Audio.scaleVolume (volumeOf (Sounds sounds) distance sound)
                                |> Audio.pan (panOf distance sound)
                                |> fadeIn sound
                        )
            )
        |> Audio.group


volumeOf : Sounds -> (ActorId -> Maybe Float) -> Playing -> Float
volumeOf sounds distance sound =
    let
        positional =
            case sound.attachedTo of
                Just actorId ->
                    distance actorId |> Maybe.map distanceVolume |> Maybe.withDefault 0

                Nothing ->
                    1
    in
    mixVolume sound.group sounds * positional


{-| Centered, unless the sound is attached to an actor in the scene.
-}
panOf : (ActorId -> Maybe Float) -> Playing -> Float
panOf distance sound =
    sound.attachedTo
        |> Maybe.andThen distance
        |> Maybe.map distancePan
        |> Maybe.withDefault 0


{-| From silence at its start to its volume `fadeIn` seconds later, as
TWP's `loopSound(sound, times, fadeInTime)`.
-}
fadeIn : Playing -> Audio -> Audio
fadeIn sound audio =
    if sound.fadeIn > 0 then
        Audio.scaleVolumeAt [ ( sound.since, 0 ), ( addSeconds sound.fadeIn sound.since, 1 ) ] audio

    else
        audio
