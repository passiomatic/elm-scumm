module Engine.Sound exposing
    ( Event
    , Group(..)
    , Handle
    , Request
    , SoundTable
    , Sounds
    , Variant
    , codec
    , distanceVolume
    , event
    , files
    , init
    , isPlaying
    , mixVolume
    , nextHandle
    , play
    , prune
    , setMixVolume
    , smallFiles
    , stop
    , stopLocal
    , toAudio
    )

{-| The game's sounds: the event table, and the sounds playing.

The table, `Sounds/Sounds.json`, is written by `scripts/convert_sounds.py`
from DeloresDev's FMOD project. Each event (keyed by its FMOD path,
`"event:/objects/doors/door_open"`) is already baked into finished MP3s:
the engine never sees FMOD's timelines, only what to play.

Scripts reach it through the `Sound` natives (`Engine.Natives.Sound`).

`Sounds` is what's playing, as data: which variant of which event, since
when, and how the script played it, as TWP's natives do: looping or
not, as music or an effect, at an actor or not. Whether a sound is still
playing is worked out from that and the table's durations, never asked of
the browser, so the game's timing (`breakwhilesound`) doesn't depend on a
file having loaded, and tests can check it. `toAudio` turns it into what
`elm-audio` plays.

Known limit: a sound whose file loads later than its first loop end (a
load slower than 8.8 s, the shortest loop among the big sounds) starts
past the loop, not wrapped back into it: `elm-audio` catches a late sound
up by its start time without looping.

See `design/Sounds.md`.

-}

import Audio exposing (Audio)
import Codec exposing (Codec)
import Dict exposing (Dict)
import Duration
import Engine exposing (ActorId)
import Random
import Time exposing (Posix)


{-| An event decoded to at least this many bytes loads the first time
it's played rather than at boot (`design/Sounds.md`, "Loading"): 71
events fall under it (33 MB in all), 28 over it (666 MB).
-}
smallEventBytes : Int
smallEventBytes =
    2000000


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


type alias SoundTable =
    { sampleRate : Int
    , events : Dict String Event
    }


{-| One FMOD event. Its gain is already in the samples.
-}
type alias Event =
    { path : String
    , variants : List Variant
    }


{-| What a sound plays as, each with its own mix volume, as TWP's sound
categories (`musicMixVolume`, `soundMixVolume`).
-}
type Group
    = Music
    | Effects


{-| One finished MP3, picked at random among its event's variants. `file`
is relative to the table's folder; `duration` is in seconds, and is what
the game's timing goes by, never the decoded file.
-}
type alias Variant =
    { file : String
    , channels : Int
    , samples : Int
    , duration : Float
    }


event : String -> SoundTable -> Maybe Event
event path table =
    Dict.get path table.events


{-| Every file of every event small enough to load at boot.
-}
smallFiles : SoundTable -> List String
smallFiles table =
    Dict.values table.events
        |> List.filter (\e -> decodedBytes e < smallEventBytes)
        |> List.concatMap (.variants >> List.map .file)


{-| What an event takes once decoded, all variants together: Web Audio
keeps 32-bit float samples, whatever the MP3's bitrate.
-}
decodedBytes : Event -> Int
decodedBytes e =
    e.variants
        |> List.map (\v -> v.samples * v.channels * 4)
        |> List.sum



-- PLAYING


{-| What's playing, and each group's mix volume, the player's settings.
-}
type Sounds
    = Sounds
        { playing : Dict Handle Playing
        , mix : { music : Float, effects : Float }
        , seed : Random.Seed

        -- The next handle `nextHandle` gives.
        , next : Handle
        }


{-| A playing sound's id, from `nextHandle`: a script's `Sound.play`
returns it.
-}
type alias Handle =
    Int


{-| How a script plays `event` under `handle`, as TWP's natives tell
it: `playSound`, `loopSound`, `playMusic`… A `loop` plays the whole file
over and over, and fades in over `fadeIn` seconds (0 for none). A
`global` sound survives `stopLocal` (DeloresDev's `GLOBAL` flag). One
`attachedTo` an actor follows its distance from the camera, as TWP's
`playObjectSound`.
-}
type alias Request =
    { handle : Handle
    , event : String
    , group : Group
    , loop : Bool
    , fadeIn : Float
    , global : Bool
    , attachedTo : Maybe ActorId
    }


type alias Playing =
    { variant : Variant
    , group : Group
    , loop : Bool
    , fadeIn : Float
    , global : Bool
    , attachedTo : Maybe ActorId
    , since : Posix
    }


init : Random.Seed -> Sounds
init seed =
    Sounds
        { playing = Dict.empty
        , mix = { music = defaultMusicVolume, effects = 1 }
        , seed = seed
        , next = 1
        }


{-| A new handle: for a script's `Sound.play`, and for a sound the engine
plays itself (an interface beep), so the two never share one.
-}
nextHandle : Sounds -> ( Handle, Sounds )
nextHandle (Sounds sounds) =
    ( sounds.next, Sounds { sounds | next = sounds.next + 1 } )


{-| Starts the request's `event` (a table path) under its `handle`, on a
variant picked at random, replacing whatever `handle` was playing. An
error for an event the table doesn't have.
-}
play : SoundTable -> Request -> Posix -> Sounds -> Result String Sounds
play table request now (Sounds sounds) =
    case Dict.get request.event table.events of
        Nothing ->
            Err ("Unknown sound event: " ++ request.event)

        Just e ->
            case e.variants of
                [] ->
                    Err ("Sound event without variants: " ++ request.event)

                first :: rest ->
                    let
                        ( variant, seed ) =
                            Random.step (Random.uniform first rest) sounds.seed

                        playing =
                            { variant = variant
                            , group = request.group
                            , loop = request.loop
                            , fadeIn = request.fadeIn
                            , global = request.global
                            , attachedTo = request.attachedTo
                            , since = now
                            }
                    in
                    Ok (Sounds { sounds | playing = Dict.insert request.handle playing sounds.playing, seed = seed })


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
        Just (addSeconds sound.variant.duration sound.since)


addSeconds : Float -> Posix -> Posix
addSeconds seconds time =
    Time.millisToPosix (Time.posixToMillis time + round (seconds * 1000))


{-| Every file the playing sounds need: what has to be loaded for them to
be heard.
-}
files : Sounds -> List String
files (Sounds sounds) =
    Dict.values sounds.playing |> List.map (.variant >> .file)


{-| A positional sound's volume at `distance` from the camera, in screen
widths.
-}
distanceVolume : Float -> Float
distanceVolume distance =
    clamp 0 1 ((silentBeyond - abs distance) / (silentBeyond - fullVolumeWithin))


{-| What `elm-audio` plays: every sound whose file has loaded (`source`),
at its group's mix volume × its distance, faded in over its `fadeIn`.
`distance` is an actor's distance from the camera in screen widths,
`Nothing` if it isn't in the current scene: a sound attached to it is
then silent, but keeps playing.
-}
toAudio : { source : String -> Maybe Audio.Source, distance : ActorId -> Maybe Float } -> Sounds -> Audio
toAudio { source, distance } (Sounds sounds) =
    Dict.values sounds.playing
        |> List.filterMap
            (\sound ->
                source sound.variant.file
                    |> Maybe.map
                        (\audioSource ->
                            Audio.audioWithConfig
                                { loop =
                                    if sound.loop then
                                        -- To the table's duration, not the
                                        -- decoded file's, which may have
                                        -- the MP3's padding past it.
                                        Just { loopStart = Duration.seconds 0, loopEnd = Duration.seconds sound.variant.duration }

                                    else
                                        Nothing
                                , playbackRate = 1
                                , startAt = Duration.seconds 0
                                }
                                audioSource
                                sound.since
                                |> Audio.scaleVolume (volumeOf (Sounds sounds) distance sound)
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


{-| From silence at its start to its volume `fadeIn` seconds later, as
TWP's `loopSound(sound, times, fadeInTime)`.
-}
fadeIn : Playing -> Audio -> Audio
fadeIn sound audio =
    if sound.fadeIn > 0 then
        Audio.scaleVolumeAt [ ( sound.since, 0 ), ( addSeconds sound.fadeIn sound.since, 1 ) ] audio

    else
        audio



-- CODECS


codec : Codec SoundTable
codec =
    Codec.object SoundTable
        |> Codec.field "sampleRate" .sampleRate Codec.int
        |> Codec.field "events" .events eventsCodec
        |> Codec.buildObject


{-| The JSON lists events in path order; keyed by path here.
-}
eventsCodec : Codec (Dict String Event)
eventsCodec =
    Codec.map
        (List.map (\e -> ( e.path, e )) >> Dict.fromList)
        Dict.values
        (Codec.list eventCodec)


eventCodec : Codec Event
eventCodec =
    Codec.object Event
        |> Codec.field "path" .path Codec.string
        |> Codec.field "variants" .variants (Codec.list variantCodec)
        |> Codec.buildObject


variantCodec : Codec Variant
variantCodec =
    Codec.object Variant
        |> Codec.field "file" .file Codec.string
        |> Codec.field "channels" .channels Codec.int
        |> Codec.field "samples" .samples Codec.int
        |> Codec.field "duration" .duration Codec.float
        |> Codec.buildObject
