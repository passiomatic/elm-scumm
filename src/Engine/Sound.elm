module Engine.Sound exposing
    ( Event
    , Group(..)
    , Handle
    , Loop
    , SoundTable
    , Sounds
    , Variant
    , codec
    , distanceVolume
    , event
    , files
    , finish
    , init
    , isGroupPaused
    , isPlaying
    , markStopped
    , natives
    , nextHandle
    , pauseGroup
    , play
    , prune
    , seedEvents
    , setGroupVolume
    , setMasterVolume
    , setMixVolume
    , setVolume
    , smallFiles
    , stop
    , stopGroup
    , stopLocal
    , syncPlaying
    , toAudio
    )

{-| The game's sounds: the event table, and the sounds playing.

The table, `Sounds/Sounds.json`, is written by `scripts/convert_sounds.py`
from DeloresDev's FMOD project. Each event (keyed by its FMOD path,
`"event:/objects/doors/door_open"`) is already baked into finished MP3s:
the engine never sees FMOD's timelines, only what to play.

Scripts reach it through the `Sound` natives (`natives`, below).

`Sounds` is what's playing, as data: which variant of which event, since
when, from where in the file, looping or not. Whether a sound is still
playing is worked out from that and the table's durations, never asked of
the browser, so the game's timing (`breakwhilesound`) doesn't depend on a
file having loaded, and tests can check it. `toAudio` turns it into what
`elm-audio` plays.

Known limit: a sound whose file loads later than its first loop end (a
load slower than 13.6 s, the shortest loop among the big sounds) starts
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
import Zak exposing (Problem(..), Value(..), World)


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


{-| The music group's mix volume to start with: at full volume the music
covers everything else (decided 2026-10-14). The FMOD project leaves the
music bus at 0 dB, and DeloresDev's own default is inside its engine. The
`paused` group follows it, as DeloresDev's options keep `paused` at the
music's volume (`Options.dinky:298-299`). An options slider would
replace this (`setMixVolume`).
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


{-| One FMOD event. `gain` is in dB: the event's master fader, plus
whatever the converter took off to keep its mix under full scale.
-}
type alias Event =
    { path : String
    , group : Group
    , positional : Bool
    , gain : Float
    , variants : List Variant
    }


{-| The FMOD bus an event plays on; each has its own volumes
(`soundMixVolume`/`soundVolume`).
-}
type Group
    = Music
    | Effects
    | Voice
    | Paused


{-| One finished MP3, picked at random among its event's variants. `file`
is relative to the table's folder; `duration` is in seconds, and is what
the game's timing goes by, never the decoded file.
-}
type alias Variant =
    { file : String
    , channels : Int
    , samples : Int
    , duration : Float
    , loop : Maybe Loop
    }


{-| Loop points in seconds, within the file: what's before `start` plays
once, what's after `end` plays when a loop is finished gracefully.
-}
type alias Loop =
    { start : Float
    , end : Float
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


{-| What's playing, and the volume settings.
-}
type Sounds
    = Sounds
        { playing : Dict Handle Playing
        , volumes : Volumes
        , seed : Random.Seed
        }


{-| A playing sound's id. Chosen by whoever starts it (the Zak native
returns it at once, before the sound reaches this model).
-}
type alias Handle =
    Int


type alias Playing =
    { event : Event
    , variant : Variant

    -- Survives `stopLocal` (DeloresDev's `GLOBAL` flag).
    , global : Bool

    -- `playSoundAt`'s actor: a positional event's volume follows its
    -- distance from the camera.
    , attachedTo : Maybe ActorId

    -- `setVolume` (DeloresDev's `soundVolume(uid, v)`).
    , volume : Float
    , clock : Clock
    , loop : LoopState
    }


{-| Where a sound is in its file: running since `since` from `from`
seconds in, or held at `at` by a paused group. `elm-audio` recognizes a
sound by its file, `since` and `from`: changing them restarts it, so only
pausing and resuming do.
-}
type Clock
    = Running { since : Posix, from : Float }
    | Held { at : Float }


{-| `Finishing` was looping until then (`finish`), and plays out from
there: the clock stays, only the loop points go, so the same sound runs
on into its tail.
-}
type LoopState
    = Once
    | Looping
    | Finishing Posix


type alias Volumes =
    { master : Float

    -- `soundMixVolume`: the player's settings.
    , mix : PerGroup Float

    -- `soundVolume` on a group: a script's temporary change.
    , runtime : PerGroup Float

    -- `pauseAllSounds`: a sound started into a paused group starts paused.
    , paused : PerGroup Bool
    }


{-| One value per group: `Group` can't key a `Dict`.
-}
type alias PerGroup a =
    { music : a
    , effects : a
    , voice : a
    , paused : a
    }


init : Random.Seed -> Sounds
init seed =
    Sounds
        { playing = Dict.empty
        , volumes =
            { master = 1
            , mix = { music = defaultMusicVolume, effects = 1, voice = 1, paused = defaultMusicVolume }
            , runtime = perGroup 1
            , paused = perGroup False
            }
        , seed = seed
        }


perGroup : a -> PerGroup a
perGroup a =
    { music = a, effects = a, voice = a, paused = a }


getGroup : Group -> PerGroup a -> a
getGroup group values =
    case group of
        Music ->
            values.music

        Effects ->
            values.effects

        Voice ->
            values.voice

        Paused ->
            values.paused


setGroup : Group -> a -> PerGroup a -> PerGroup a
setGroup group a values =
    case group of
        Music ->
            { values | music = a }

        Effects ->
            { values | effects = a }

        Voice ->
            { values | voice = a }

        Paused ->
            { values | paused = a }


{-| Starts `event` (a table path) under `handle`, on a variant picked at
random, replacing whatever `handle` was playing. Starts paused if its
group is. An error for an event the table doesn't have.
-}
play : SoundTable -> { handle : Handle, event : String, global : Bool, attachedTo : Maybe ActorId } -> Posix -> Sounds -> Result String Sounds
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
                            { event = e
                            , variant = variant
                            , global = request.global
                            , attachedTo = request.attachedTo
                            , volume = 1
                            , clock =
                                if getGroup e.group sounds.volumes.paused then
                                    Held { at = 0 }

                                else
                                    Running { since = now, from = 0 }
                            , loop =
                                case variant.loop of
                                    Just _ ->
                                        Looping

                                    Nothing ->
                                        Once
                            }
                    in
                    Ok (Sounds { sounds | playing = Dict.insert request.handle playing sounds.playing, seed = seed })


{-| Stops a sound at once. A handle that isn't playing is ignored.
-}
stop : Handle -> Sounds -> Sounds
stop handle (Sounds sounds) =
    Sounds { sounds | playing = Dict.remove handle sounds.playing }


{-| Ends a loop gracefully (DeloresDev's `soundParam(uid, "done", YES)`):
it stops looping, and plays out its current pass and its tail. Anything
else is left alone.
-}
finish : Handle -> Posix -> Sounds -> Sounds
finish handle now =
    updatePlaying handle
        (\sound ->
            case ( sound.loop, sound.clock ) of
                ( Looping, Running _ ) ->
                    { sound | loop = Finishing now }

                -- Resumed, it plays straight on from where it was paused.
                ( Looping, Held _ ) ->
                    { sound | loop = Once }

                _ ->
                    sound
        )


setVolume : Handle -> Float -> Sounds -> Sounds
setVolume handle volume =
    updatePlaying handle (\sound -> { sound | volume = max 0 volume })


updatePlaying : Handle -> (Playing -> Playing) -> Sounds -> Sounds
updatePlaying handle f (Sounds sounds) =
    Sounds { sounds | playing = Dict.update handle (Maybe.map f) sounds.playing }


{-| A group's mix volume, the player's setting (`soundMixVolume`).
-}
setMixVolume : Group -> Float -> Sounds -> Sounds
setMixVolume group volume =
    updateVolumes (\volumes -> { volumes | mix = setGroup group (max 0 volume) volumes.mix })


{-| A group's runtime volume, a script's temporary change on top of the
mix (`soundVolume` on a group).
-}
setGroupVolume : Group -> Float -> Sounds -> Sounds
setGroupVolume group volume =
    updateVolumes (\volumes -> { volumes | runtime = setGroup group (max 0 volume) volumes.runtime })


setMasterVolume : Float -> Sounds -> Sounds
setMasterVolume volume =
    updateVolumes (\volumes -> { volumes | master = max 0 volume })


updateVolumes : (Volumes -> Volumes) -> Sounds -> Sounds
updateVolumes f (Sounds sounds) =
    Sounds { sounds | volumes = f sounds.volumes }


{-| Pauses or resumes a group (`pauseAllSounds`). A paused sound keeps its
place; resumed, it starts again from there. A finishing loop comes back
as a one-shot, since all that's left of it is a straight play to the end.
-}
pauseGroup : Group -> Bool -> Posix -> Sounds -> Sounds
pauseGroup group paused now (Sounds sounds) =
    let
        volumes =
            sounds.volumes

        change sound =
            if sound.event.group /= group then
                sound

            else
                case ( paused, sound.clock ) of
                    ( True, Running _ ) ->
                        { sound
                            | clock = Held { at = position now sound }
                            , loop =
                                case sound.loop of
                                    Finishing _ ->
                                        Once

                                    loop ->
                                        loop
                        }

                    ( False, Held { at } ) ->
                        { sound | clock = Running { since = now, from = at } }

                    _ ->
                        sound
    in
    Sounds
        { sounds
            | playing = Dict.map (\_ sound -> change sound) sounds.playing
            , volumes = { volumes | paused = setGroup group paused volumes.paused }
        }


isGroupPaused : Group -> Sounds -> Bool
isGroupPaused group (Sounds sounds) =
    getGroup group sounds.volumes.paused


{-| Stops every sound of a group (`stopAllSounds`).
-}
stopGroup : Group -> Sounds -> Sounds
stopGroup group =
    keep (\sound -> sound.event.group /= group)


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
not past its end, as heard (`stillPlaying`). A paused sound is still
playing.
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


{-| When a sound ends: `Nothing` while it loops, or while it's paused.
-}
endsAt : Playing -> Maybe Posix
endsAt sound =
    case sound.clock of
        Held _ ->
            Nothing

        Running { since, from } ->
            case ( sound.loop, sound.variant.loop ) of
                ( Looping, Just _ ) ->
                    Nothing

                ( Finishing finishedAt, _ ) ->
                    Just (addSeconds (sound.variant.duration - position finishedAt sound) finishedAt)

                _ ->
                    Just (addSeconds (sound.variant.duration - from) since)


{-| Seconds into the file at `now`. A loop wraps between its loop points;
a finishing one wraps until it was finished, then runs straight on.
-}
position : Posix -> Playing -> Float
position now sound =
    case sound.clock of
        Held { at } ->
            at

        Running { since, from } ->
            let
                at time =
                    from + secondsBetween since time
            in
            case ( sound.loop, sound.variant.loop ) of
                ( Looping, Just loop ) ->
                    wrap loop (at now)

                ( Finishing finishedAt, Just loop ) ->
                    wrap loop (at finishedAt) + secondsBetween finishedAt now

                _ ->
                    at now


wrap : Loop -> Float -> Float
wrap loop seconds =
    let
        length =
            loop.end - loop.start
    in
    if seconds < loop.end || length <= 0 then
        seconds

    else
        loop.start + (seconds - loop.start - length * toFloat (floor ((seconds - loop.start) / length)))


secondsBetween : Posix -> Posix -> Float
secondsBetween from to =
    toFloat (Time.posixToMillis to - Time.posixToMillis from) / 1000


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


{-| What `elm-audio` plays: every running sound whose file has loaded
(`source`), at master × mix × runtime × its own volume × its event's
gain × its distance. `distance` is an actor's distance from the camera
in screen widths, `Nothing` if it isn't in the current scene: a sound
attached to it is then silent, but keeps playing. Only events marked
positional follow distance, as in DeloresDev, where `playSoundAt` on a
non-positional event just plays it.
-}
toAudio : { source : String -> Maybe Audio.Source, distance : ActorId -> Maybe Float } -> Sounds -> Audio
toAudio { source, distance } (Sounds sounds) =
    Dict.values sounds.playing
        |> List.filterMap
            (\sound ->
                case ( sound.clock, source sound.variant.file ) of
                    ( Running { since, from }, Just audioSource ) ->
                        Audio.audioWithConfig
                            { loop =
                                case sound.loop of
                                    Looping ->
                                        sound.variant.loop
                                            |> Maybe.map (\loop -> { loopStart = Duration.seconds loop.start, loopEnd = Duration.seconds loop.end })

                                    _ ->
                                        Nothing
                            , playbackRate = 1
                            , startAt = Duration.seconds from
                            }
                            audioSource
                            since
                            |> Audio.scaleVolume (volumeOf sounds.volumes distance sound)
                            |> Just

                    _ ->
                        Nothing
            )
        |> Audio.group


volumeOf : Volumes -> (ActorId -> Maybe Float) -> Playing -> Float
volumeOf volumes distance sound =
    let
        group =
            sound.event.group

        positional =
            case ( sound.event.positional, sound.attachedTo ) of
                ( True, Just actorId ) ->
                    distance actorId |> Maybe.map distanceVolume |> Maybe.withDefault 0

                _ ->
                    1
    in
    volumes.master
        * getGroup group volumes.mix
        * getGroup group volumes.runtime
        * sound.volume
        * (10 ^ (sound.event.gain / 20))
        * positional



-- NATIVES


{-| The `Sound` natives scripts play sounds with (`design/Sounds.md`,
phase 4), and the world state they share with the engine:

  - `_sound_events`: the table's event paths, so `Sound.define` can warn
    about a mistyped one (`seedEvents`); `nil` without a table, when
    everything is accepted and nothing is heard;
  - `_next_sound_handle`: the next handle `Sound.play` hands out;
  - `_sounds_playing`: the handles still playing, as keys (the handle as
    a string, set to `true`). A native adds or removes one at once, since
    its effect only reaches `Sounds` on the next frame; every frame the
    engine removes the rest that have ended (`syncPlaying`). So it only
    ever holds live sounds.

A native only queues an effect (`sound_play`, `sound_stop`,
`sound_finish`); `Engine.toWorldChange` turns it into a `WorldChange` the
game applies to `Sounds`.

-}
natives : List ( String, Zak.Native game )
natives =
    [ ( "Sound"
      , Zak.nativeTable
            [ ( "define", Zak.nativeExpression defineSource )
            , ( "play", Zak.nativeFunction (playNative False) )
            , ( "play_global", Zak.nativeFunction (playNative True) )
            , ( "play_at", Zak.nativeFunction playAtNative )
            , ( "stop", Zak.nativeFunction stopNative )
            , ( "finish", Zak.nativeFunction finishNative )
            , ( "is_playing", Zak.nativeFunction isPlayingNative )
            ]
      )

    -- Natives, not script globals, so `Sound.define`'s Zak source sees
    -- them; the engine sets them with `Zak.setGlobal`.
    , ( "_sound_events", Zak.nativeConstant Nil )
    , ( "_next_sound_handle", Zak.nativeConstant (Number 1) )
    , ( "_sounds_playing", Zak.nativeExpression "{}" )
    ]


{-| `Sound.define(path)` (DeloresDev's `defineSound`): the path itself,
after a warning if the table doesn't have it. Only a warning, like
`_check_verbs`: a mistyped sound is silent, it doesn't stop the boot.
-}
defineSource : String
defineSource =
    """function(path):
    if _sound_events != nil and not (path in _sound_events):
        Debug.log_warning(String.format("Unknown sound event: %s", [path]))
    end
    return path
end"""


{-| `Sound.play(id)` and `Sound.play_global(id)` (DeloresDev's
`playSound(id[, GLOBAL])`): a local sound stops when the scene is left.
-}
playNative : Bool -> List Value -> World game -> Result Problem ( Value, World game )
playNative global args world =
    case args of
        [ String path ] ->
            Ok (start path global Nil world)

        [ other ] ->
            Err (TypeError { expected = "a sound (from Sounds)", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Sound.play_at(id, actor)` (DeloresDev's `playSoundAt`): a local
sound whose volume follows the actor's distance from the camera, if the
event is positional.
-}
playAtNative : List Value -> World game -> Result Problem ( Value, World game )
playAtNative args world =
    case args of
        [ String path, actorValue ] ->
            case Engine.actorId world actorValue of
                Just actorId ->
                    Ok (start path False (Engine.idValue actorId) world)

                Nothing ->
                    Err (TypeError { expected = "an actor table (with an id field)", got = actorValue })

        [ other, _ ] ->
            Err (TypeError { expected = "a sound (from Sounds)", got = other })

        _ ->
            Err (WrongArgCount { expected = 2, got = List.length args })


{-| Hands out the next handle, marks it playing, and queues the sound.
-}
start : String -> Bool -> Value -> World game -> ( Value, World game )
start path global actor world =
    let
        ( handle, world1 ) =
            nextHandle world
    in
    ( Number (toFloat handle)
    , world1
        |> markPlaying handle
        |> Zak.emitEffect "sound_play" [ Number (toFloat handle), String path, Bool global, actor ]
    )


{-| A new handle, from `_next_sound_handle`: for a script's `Sound.play`,
and for a sound the engine plays itself (an interface beep), so the two
never share one.
-}
nextHandle : World game -> ( Handle, World game )
nextHandle world =
    let
        handle =
            case Zak.getGlobal "_next_sound_handle" world of
                Just (Number next) ->
                    round next

                _ ->
                    1
    in
    ( handle, Zak.setGlobal "_next_sound_handle" (Number (toFloat (handle + 1))) world )


{-| `Sound.stop(handle)` (DeloresDev's `stopSound`): `nil`, so
`sid = Sound.stop(sid)` clears a handle. A `nil` or ended handle is
ignored.
-}
stopNative : List Value -> World game -> Result Problem ( Value, World game )
stopNative =
    handleNative "sound_stop" markStopped


{-| `Sound.finish(handle)` (DeloresDev's `soundParam(uid, "done", YES)`):
a loop plays out its current pass and its tail, and stays playing until
then.
-}
finishNative : List Value -> World game -> Result Problem ( Value, World game )
finishNative =
    handleNative "sound_finish" (\_ world -> world)


{-| A native taking one handle: `mark` updates `_sounds_playing` at once,
then `effect` is queued. A `nil` handle is ignored.
-}
handleNative : String -> (Handle -> World game -> World game) -> List Value -> World game -> Result Problem ( Value, World game )
handleNative effect mark args world =
    case args of
        [ Nil ] ->
            Ok ( Nil, world )

        [ Number handle ] ->
            Ok ( Nil, world |> mark (round handle) |> Zak.emitEffect effect [ Number handle ] )

        [ other ] ->
            Err (TypeError { expected = "a sound handle (from Sound.play)", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


{-| `Sound.is_playing(handle)` (DeloresDev's `isSoundPlaying`); `false`
for `nil`.
-}
isPlayingNative : List Value -> World game -> Result Problem ( Value, World game )
isPlayingNative args world =
    case args of
        [ Nil ] ->
            Ok ( Bool False, world )

        [ Number handle ] ->
            let
                playing =
                    case Zak.getGlobal "_sounds_playing" world of
                        Just table ->
                            Zak.getField (String.fromInt (round handle)) table world == Just (Bool True)

                        Nothing ->
                            False
            in
            Ok ( Bool playing, world )

        [ other ] ->
            Err (TypeError { expected = "a sound handle (from Sound.play)", got = other })

        _ ->
            Err (WrongArgCount { expected = 1, got = List.length args })


markPlaying : Handle -> World game -> World game
markPlaying handle world =
    case Zak.getGlobal "_sounds_playing" world of
        Just table ->
            Zak.setField (String.fromInt handle) (Bool True) table world

        Nothing ->
            world


{-| A handle that won't play anymore: `Sound.stop`, or its sound failed
to start (an unknown event, no table).
-}
markStopped : Handle -> World game -> World game
markStopped handle world =
    case Zak.getGlobal "_sounds_playing" world of
        Just table ->
            Zak.removeField (String.fromInt handle) table world

        Nothing ->
            world


{-| Keeps a handle in `_sounds_playing` only while `sounds` plays it, or
a `SoundPlay` still in the queue (`queued`) will start it: a script's
`Sound.play` this frame, which `Sounds` only sees next frame.

Every key is checked, not just the sounds that ended this frame, so none
is left behind by a sound that started and stopped in the same frame (a
local sound and a scene change), or by a play dropped from the queue.
Only ever removes, so a handle `Sound.stop` took out stays out.

-}
syncPlaying : Sounds -> List Handle -> World game -> World game
syncPlaying (Sounds sounds) queued world =
    let
        live key =
            case String.toInt key of
                Just handle ->
                    Dict.member handle sounds.playing || List.member handle queued

                Nothing ->
                    False
    in
    case Zak.getGlobal "_sounds_playing" world of
        Just table ->
            Zak.fields table world
                |> Maybe.map Dict.keys
                |> Maybe.withDefault []
                |> List.filter (not << live)
                |> List.foldl (\key -> Zak.removeField key table) world

        Nothing ->
            world


{-| Gives `Sound.define` the table's event paths (`_sound_events`), once,
before the boot scripts run.
-}
seedEvents : SoundTable -> World game -> World game
seedEvents table world =
    let
        ( events, world1 ) =
            Zak.newTable (Dict.keys table.events |> List.map (\path -> ( path, Bool True ))) world
    in
    Zak.setGlobal "_sound_events" events world1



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
        |> Codec.field "group" .group groupCodec
        |> Codec.field "positional" .positional Codec.bool
        |> Codec.field "gain" .gain Codec.float
        |> Codec.field "variants" .variants (Codec.list variantCodec)
        |> Codec.buildObject


groupCodec : Codec Group
groupCodec =
    Codec.enum Codec.string
        [ ( "music", Music )
        , ( "effects", Effects )
        , ( "voice", Voice )
        , ( "paused", Paused )
        ]


variantCodec : Codec Variant
variantCodec =
    Codec.object Variant
        |> Codec.field "file" .file Codec.string
        |> Codec.field "channels" .channels Codec.int
        |> Codec.field "samples" .samples Codec.int
        |> Codec.field "duration" .duration Codec.float
        |> Codec.field "loop" .loop (Codec.nullable loopCodec)
        |> Codec.buildObject


loopCodec : Codec Loop
loopCodec =
    Codec.object Loop
        |> Codec.field "start" .start Codec.float
        |> Codec.field "end" .end Codec.float
        |> Codec.buildObject
