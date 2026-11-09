# Sounds

How DeloresDev and TWP handle audio, what the Dinky scripts actually use, and the requirements that follow for this engine. It's a working design log, like the other `design/` docs. Phases 1 to 6 of the [roadmap](#roadmap) are done; what's left is under [Later](#later) and [Open questions](#open-questions).

**Sources:**
- DeloresDev, local checkout `~/Projects/DeloresDev`:
  - docs: `HelpDocsHtml/sounds.html` (the real reference; `HelpDocs/Sounds.hdoc` is empty apart from its header), `HelpDocsHtml/threads.html` (`breakwhilesound`);
  - scripts: `Scripts/Helpers/SoundHelpers.dinky`, `Scripts/Helpers/SystemHelpers.dinky`, `Scripts/Helpers/Options.dinky`, `Scripts/Defines/DefineSounds.dinky`, `Scripts/Defines/DefineActors.dinky`, `Scripts/Defines.dinky`, `Scripts/Rooms/*.dinky`;
  - data: `Animation/*.json` (frame triggers);
  - audio: `Sounds/MasterBank.bank` (FMOD-packed, 39 MB), `Source/FMODSound/` (the FMOD Studio project: `DeloresDev.fspro`, `Metadata/`, `Assets/`).

  DeloresDev's engine source isn't public, so its side comes from the scripts, docs and data.
- TWP (`engines/twp` in ScummVM, master as of 2026-10-13), fetched with `gh`: `soundlib.cpp`, `audio.{h,cpp}`, `syslib.cpp`, `object.cpp`, `scenegraph.cpp`, `motor.cpp`, `lip.cpp`, `twp.cpp`, `resmanager.{h,cpp}`, `savegame.cpp`.
- This engine: `src/Engine/Animation.elm` (`triggers` already decoded), `Delores/**/*.zak` (the commented-out calls).

Usage counts are `grep -w` over DeloresDev's `Scripts/`. Points marked *(inferred)* are readings of the code or scripts, not something stated in them. Points marked *(unverified)* still need checking.

## The big picture

**DeloresDev's script API is thin because FMOD does most of the work.** Loops, random variants, fades, 3D placement and "end this loop gracefully" are all authored inside the FMOD project as event properties. Scripts only start events, keep the returned handle, and stop, adjust or wait on it. The `sounds.html` doc says so outright: `stopSound()` "abruptly stops the sound. In you want to fade out a sound (or music) that needs to be setup within FMOD for each sound using parameters."

**TWP has no FMOD.** It plays raw `.ogg`/`.wav` files from its packs and implements looping, fades, mix volumes and positional audio in the engine itself. That makes it useful evidence for *what FMOD was doing* for DeloresDev, but its API differs and the ScummVM port has bugs (see [TWP](#twp)).

So whatever we build has to replace FMOD's part too, not just provide the natives.

## DeloresDev

### Natives

| Native | Uses | What it does |
|---|---|---|
| `defineSound(path)` | 110 | Takes an FMOD event path, returns a sound id (`sounds.html`). All 110 are in `Defines/DefineSounds.dinky` |
| `playSound(id \| path [, GLOBAL])` | 83 | Plays an event, returns a handle (a "uid"). Without `GLOBAL` the sound is *local* and is killed when leaving the room (`sounds.html`) |
| `playSoundAt(id, target)` | 54 | Positional 2D sound, tracked as the camera moves. The doc says the target is a "point"; every script passes an object or actor. The doc adds that one-shots shouldn't use it, but calling it on a non-2D event is cheap |
| `stopSound(uid)` | 27 | Abrupt stop. A uid that isn't playing is silently ignored |
| `soundParam(uid, name, value)` | 2 | Sets an FMOD parameter on a playing instance. Both uses are `"done"` (see [Graceful loop end](#graceful-loop-end)) |
| `isSoundPlaying(uid)` | 5 | Whether the instance is still playing |
| `breakwhilesound(uid)` | 5 | Suspends the thread while the sound plays (`threads.html`) |
| `stopLocalSounds()` | 1 | Stops every sound not started with `GLOBAL` |
| `stopAllSounds(group = "master")` | 2 | Stops every sound in a group. Both uses are `"paused"` |
| `pauseAllSounds(group, state)` | 24 | Pauses or resumes a group |
| `soundMixVolume(group[, v])` | 33 | Gets or sets a group's mix volume. Saved by the engine and shown in the options UI |
| `soundVolume(group \| uid[, v])` | 6 | A second multiplier applied after the mix volume. Not saved: "it can be used to mute the music without effecting the overall game volume settings" |
| `playSoundVolume`, `validateSound`, `loadSoundBank`, `soundListenerAt` | 0 | Documented only |

Notes:
- **`soundVolume` takes a uid too.** The doc only mentions groups, but `SoundHelpers.dinky:35,43` calls `soundVolume(global_music_sid, 0.0)`. So per-instance volume is needed, not just per-group.
- **Groups.** The doc lists `music`, `effects`, `voice` and `master`. Scripts also use `paused` (the pause-menu music, see [Pause menu](#pause-menu)).
- **`playSoundVolume`'s doc example** actually calls `playSound(SOUNDID(rain), 0.5)`. Nothing uses either form.
- **No length query.** No native returns a sound's duration. Scripts only wait for the end or poll.

### Identity and handles

- **Sound ids.** `SOUNDID(x)` is a macro for the global `::_sid_x` (`Defines.dinky:26`). The convention is `SOUNDID(doorOpen) = defineSound("event:/objects/doors/door_open")` (`DefineSounds.dinky:25`). Event folders: `ui/`, `objects/{doors,misc,ambients}/`, `foot_steps/`, `misc/`, `ambients/`, `music/`, `vocalizations/{,jibber/}`.
- **Instance handles.** Every play returns a fresh uid. Scripts keep it in a variable to stop or adjust that one instance later.
- **`x = stopSound(x)`** is a common idiom (`SoundHelpers.dinky:70`, `Rooms/Nickel.dinky:40`, `Rooms/StartScreen.dinky:9`), so `stopSound` returns something falsy that clears the handle *(inferred)*.
- **`GLOBAL_SOUND = 0x00000001`** (`Defines.dinky:204`). Only `SoundHelpers.dinky` passes it (lines 19, 37, 62, 84): music and ambience. Everything else is local.

### Graceful loop end

Instead of `stopSound`, a loop can be told to finish: `soundParam(dripping_sid, "done", YES)` (`Rooms/MainStreet.dinky:164`) and `soundParam(actor._jibber_sid, "done", YES)` (`SystemHelpers.dinky:1075`). In the FMOD project, events such as `water_dripping` and `music/town` have a condition on the `done` parameter that exits the loop region and plays out the tail. Our replacement needs an equivalent: "stop looping, let the current pass (or a tail) finish".

### Scene-level patterns

- **Music and ambience are declared per room.** Rooms set `music_pool = "town"` and `ambient_sound = SOUNDID(ambient_town)` (e.g. `Rooms/MainStreet.dinky:9-10`; 13 rooms do this). `_enterRoom` stage 2 (`SystemHelpers.dinky:362-369`) calls:
  - `startMusicPool(pool)` (`SoundHelpers.dinky:46-63`): does nothing if the same pool is already playing, so music carries over between rooms that share it. Otherwise it stops the old music and plays the pool's event with `GLOBAL_SOUND`. A pool is one event (`town` → `SOUNDID(town_music)`, and so on), not a playlist.
  - `startAmbient(sound)` (`SoundHelpers.dinky:75-85`): same idea for the ambient loop. A room without one calls `stopAmbient()`.
  - Both are skipped while `suspend_music` / `suspend_ambients` are set (`Rooms/Ending.dinky:78-80`).
- **`_exitRoom` calls `stopLocalSounds()`** (`SystemHelpers.dinky:396`). Every non-global sound dies on scene exit.
- **Per-object sounds.** An object with a `sound` field (a value or a function) gets `playSoundAt` on enter, with the handle stored in `object._soundid`, and `_exitObject` stops it (`SystemHelpers.dinky:443-448, 482-485`). No room in the checkout sets it.
- **Loops started by `enter` code**, from invisible emitter objects placed in Wimpy: `Rooms/Diner.dinky:186-187` (sizzle, hot dog machine), `Rooms/BookStore.dinky:206-207` (`Wimpy/BookStore.wimpy:586,595`). They're local, so they die on exit.
- **Random one-shots from looping threads**, e.g. the flickering neon (`Rooms/MainStreet.dinky:15-40`).
- **Ducking.** `playRoomMusic` / `stopRoomMusic` set the global music instance's volume to 0 and back to 1 while a room plays its own music (Bathroom, `Rooms/Bathroom.dinky:33-63`). The radio uses `soundVolume("music", 0.0)` (`Helpers/Helpers.dinky:49-63`).
- **Sounds named in data:** `door_sound = { open = ..., close = ... }` (`Rooms/QuickiePal.dinky:109`, played at `SystemHelpers.dinky:175-200`) and `pickup_sound` (`InventoryHelpers.dinky:143-146`).

### Animation triggers and footsteps

- **Data.** Each animation layer has a `triggers` array aligned with its frames: `null` or a string (`Animation/DeloresAnimation.json:3379-3388`). We already decode it (`src/Engine/Animation.elm`, `Layer.triggers`).
- **Dispatch.** The engine calls `_triggerSound(actor, name)` when playback reaches a frame with a trigger (`SystemHelpers.dinky:1182-1197`):
  - `"step"` plays `actor.footstep_sound` at the actor;
  - anything else goes to `actor.triggerSound(name)`, e.g. the sheriff's `coin_flip`.
- **Footstep sounds** are per actor: `footstep_sound = SOUNDID(footstep_normal)` (`DefineActors.dinky:16, 86, 245`). Setting it to 0 silences steps (`Rooms/Ending.dinky:162`).
- **Trigger names across the 9 animation files:** `step` ×24, `coin_flip` ×24, `dance_swish` ×11, `package` ×4, `dance_moonwalk` ×4, other dance names, `low_boom` ×3, `kick_can`, `liquid_spill`. Also `@`-prefixed ones (`@1` ×6, `@4`, `@soundEyeDrop` ×2, `@soundLetterOpenDelores`) that no script handles: they look like TWP's format (see below) left over in the data *(inferred)*.
- **`.wimpy` files hold no sound data**, only the emitter objects.

### Talk-blips ("jibber")

- There are **no voice files**. All 176 actor lines in the Yacks are text only.
- Each actor has a `jibber_sid` (14 actors, `DefineActors.dinky`). `_startSayline` plays it (`SystemHelpers.dinky:1061-1062`) and `_doneSayline` ends it with `soundParam(..., "done", YES)` (`:1075`).
- It's behind `SETTING(jibber)`, which defaults to 0 (`Settings.dinky:76`) and has no options toggle. So Delores ships with blips off.
- The 14 jibber events are in the shipped `MasterBank.strings.bank` but **missing from the FMOD source project**, so we have no source audio for them.
- **Dropped (decided 2026-10-14):** there's no audio for them, and the game as shipped plays without them. Not to be confused with TWP's spoken dialogue, which Delores doesn't have.

### Pause menu

Opening the pause or options screen pauses the `music`, `effects` and `voice` groups, then plays `pause_music` on the `paused` group at a quarter of the music volume. Closing it resumes everything and calls `stopAllSounds("paused")` (`SystemHelpers.dinky:1211-1233`, `Options.dinky:223-253`). `Options.dinky:249` and `:253` set the paused volume to /4 and then straight back to full, which looks like a script bug.

### Volume settings

- The options sliders set the `music` and `effects` mix volumes in 0.1 steps, clamped to 0..2.0 (`Options.dinky:291-313`). Music is mirrored to `paused`. There's no voice slider.
- The scripts don't save these; per the doc the engine persists mix volumes.
- Hover sounds are behind a `hover_beep` setting (`Settings.dinky:68`, `SystemHelpers.dinky:931`).

### Timing dependencies

- `breakwhilesound(uid)`: flush then wait (`Rooms/Bathroom.dinky:78-89`), `breakwhilesound(playSoundAt(SOUNDID(groan), delores))` (`Rooms/Alleyway.dinky:215`), also `Inventory.dinky:57`, `Yacks/Sandy.yack:129`, `Yacks/Lenore.yack:167`.
- `while (isSoundPlaying(sid)) { actorQuickReach(...); breaktime(0.5, 0.75) }`: the sound's length paces an animation loop (`Rooms/MainStreet.dinky:138-147`, `Rooms/Alleyway.dinky:230-234`, `Rooms/PostOffice.dinky:165`). Our `Delores/Scenes/PostOffice.zak` port fakes this with a fixed count.

### The FMOD project (our audio source)

The shipped `Sounds/MasterBank.bank` is FMOD-packed. The usable source is `Source/FMODSound/`:
- **99 events, 203 audio files (~48 MB, ~28 minutes in total; the longest is 399 s).**
  - 144 `.wav`, 59 `.ogg`;
  - 124 mono, 79 stereo;
  - mostly 44.1 kHz, with some at 11, 22, 48 and 96 kHz.
- **Buses:** `music`, `effects`, `voice`, `paused`, plus a `Reverb` return. **VCAs:** master, music, effects, voice, paused.
- **Parameters:** `done`, `num`, `radio_volume` (also `health`, `ui_selection_type`, apparently unused).
- **What the events rely on:**
  - 23 events have loop regions: all ambients, most music, and loops like `trash_fire`, `water_running`, `title_hum`, `plant_snapping`;
  - 40 multi-sound containers, i.e. a random variant per play (footsteps, groans, button clicks);
  - one scatterer (`ambients/town`), which plays random one-shots at random times;
  - about 30 events are 3D via a spatializer: footsteps, object ambients, `coin_flip`, `glitch`;
  - routing: music to `music`, `pause_music` to `paused`, everything else to `effects`.
- **Coverage:** every path the scripts define exists in the project except the 14 jibbers. The project also has `foot_steps/dance_moonwalk` (triggered by animations but with no `SOUNDID` or handler) and `system/error` / `system/warning` (probably engine-internal).

The event metadata is XML under `Metadata/`, so the event table below can be generated from it rather than written by hand *(inferred; the XML format isn't studied yet)*.

## TWP

Evidence for how an engine without FMOD covers the same ground. The ScummVM port has several bugs, marked **[port bug]**; where the code and the doc comments (lifted from the original engine's docs) disagree, the comments are the better guide.

### Natives (`soundlib.cpp:376-395`)

| Native | What it does |
|---|---|
| `defineSound(file)` | Creates a definition without loading the file (`:85-94`). `loadSound(def)` preloads it |
| `playSound(def)`, `playMusic(def)` | Play once in the sound or music category, return an instance id |
| `loopSound(def, [loopTimes = -1], [fadeIn = 0])`, `loopMusic(...)` | Loop; -1 is forever |
| `playObjectSound(def, obj, [loopTimes = 1], [fadeIn = 0])` | Stops the object's previous sound first, so one tracked sound per object (`:122-146`) |
| `loopObjectSound(def, obj, ...)` | Attached to the object, not tracked (`:221-244`) |
| `actorSound(obj, trigNum, snd... \| [snds] \| 0)` | Binds animation trigger `@trigNum` to a random pick from the sounds; `0` unbinds (`:49-78`) |
| `stopSound(id)`, `fadeOutSound(id, secs)` | Stop now, or fade out |
| `isSoundPlaying(id)`, `soundVolume(id, vol)` | Query, per-instance volume |
| `stopAllSounds()` | `_mixer->stopAll()` |
| `masterSoundVolume`, `musicMixVolume`, `soundMixVolume`, `talkieMixVolume` | Getter/setters, 0..1 |
| `breakwhilesound(id)` (`syslib.cpp:439-443`) | Waits while the sound plays; `breakwhilerunning` also accepts sound instance ids |

`playSoundAt`, `soundParam` and a duration query don't exist in TWP.

### Model

- **Two id spaces:** definitions (200000–250000) and instances (250000–300000), both from counters (`resmanager.h:45-48`). Definitions are made at boot, so their ids are stable across sessions.
- **Stop, fade, volume and isPlaying accept an instance id or a definition id**; a definition id means every playing instance of it ("all cricket sounds", `soundlib.cpp:361`). They also accept a channel number 1..32.
- **32 channels** (`audio.h:38-40`). When all are busy, `play` returns 0.
- **Three categories:** sound, music, talkie. Effective volume is master × category × instance × fade × positional, recomputed every frame (`audio.cpp:147-192`).
- **Positional audio** (`audio.cpp:169-189`), from the camera x and the object's x only:
  - full volume within ¼ screen width, silent beyond 1.5 screen widths, linear in between;
  - pan = `clamp((objX - camX) / (w / 2), -1, 1)`;
  - an object outside the current room is muted, not stopped.
- **Animation triggers** (`object.cpp:248-267`, `scenegraph.cpp:359-383`): fire on frame advance and on the loop wrap, not on frame 0 of the first start.
  - `"@N"` plays a random pick from the `actorSound` set, positionally (footsteps).
  - `"@name"` plays the global sound `name`, not positionally.
- **Room change:** `exitRoom` stops everything (`twp.cpp:1678-1681`), but looping slots restart from the beginning on the next update (`audio.cpp:211-227`). So one-shots die and loops survive with a restart; it's unclear whether the original behaved this way.
- **Voice lines (talkies)**, which DeloresDev doesn't have:
  - file `KEY_id.ogg` plus a `KEY_id.lip` lip-sync file (`motor.cpp:474-489`);
  - the clip length sets how long the line stays up;
  - the mouth follows the playback position (`motor.cpp:420-428`);
  - without voice, the line lasts `(1.5 + 0.025 · chars) / 0.7` s, minimum 0.2 s (`motor.cpp:360-376`).
- **Formats:** `.ogg` and `.wav`, read fully into memory and decoded as a stream (`audio.cpp:37-72`).
- **Save games hold no audio state** (`savegame.cpp`). Music after a load comes back through room `enter` scripts.

### Music

How TWP's own scripts play music, from its unpacked game data (`ggpack1/` in the sibling `Thimbleweed Park Game Data/Extracted` checkout; its files stay out of this repo). The engine's part is only the natives above; the rest is script, in `MusicHelpers.nut` (the bare line numbers below).

- **Files.** Every track is a plain `.ogg` (44.1 kHz stereo Vorbis), named in `DefineSounds.nut`: `musicTownA <- defineSound("DINER_A.ogg")` to `musicTownF` (`DefineSounds.nut:979-984`), `musicStartScreen`, `musicCredits`, and so on. There's no FMOD and no sound bank.
- **A pool is a playlist**: an array of short tracks, such as `townMusicPool <- [ musicTownA, … musicTownF ]` (`:26`). There are 13, for the town, the circus, the mansion, the hotel and so on (the sewer reuses the town's), plus one for act 4.
- **Rooms start a pool** from their `enter` function, through one function per pool: `MainStreet.enter` calls `musicTown()` (`MainStreet.nut:58`), which is `startMusic(0, townMusicPool)` (`:47-49`). In act 4, all of these but the elevator's play the act 4 pool instead.
- **`startMusic`** (`:129-191`):
  - does nothing if the same pool is already playing, so the music carries over between rooms that share it;
  - picks a random track from the pool and plays it **once** (`playMusic`, not `loopMusic`);
  - fades the old pool's track out and the new one in over `MUSIC_FADE_TIME`, 0.5 s (`:21`);
  - with the `preloadMusic` setting on, picks the next track at once and preloads it, trying three times not to pick the one now playing (`:155-171`).
- **A watcher thread keeps it going** (`_startWatchMusic`, `:109-126`): it waits for the track to end (`breakwhilesound`, `:114`), then calls `startMusic` again for the next random track of the same pool, with no fade.
- `stopMusic(fade_time)` (`:237-250`) stops the watcher and the track.

**DeloresDev does the same thing inside FMOD.** Its `music/town` event is a "loop playlist" (see [FMOD events are baked at build time](#fmod-events-are-baked-at-build-time)), and TWP's six town tracks last 12.8, 14.4, 16.0, 16.0, 22.4 and 28.8 s, the lengths of `music/town`'s variations, which run from 12.8 s up to its 28.8 s region. They're very likely the same six pieces, so the FMOD event wraps what TWP's scripts do by hand.

**What it means for this engine.** We bake each pool into one shuffled file that loops ([decided 2026-10-14](#fmod-events-are-baked-at-build-time)), because the FMOD event hid the playlist. TWP's model needs no baking: one file per track, and a Zak thread that waits for the track to end and picks the next. The engine would only need to play a sound once and wait for it to end. `Sound.play` and `Sound.is_playing` exist, but there's no native that waits for a sound, like TWP's `breakwhilesound`. Maniac Mansion's music is already plain files in this shape. A candidate model for [simplifying the sound model](#open-questions), not a decision.

### Port bugs (don't copy)

- `playSoundVolume` ignores its volume (`soundlib.cpp:176-183`).
- `loopSound` / `loopObjectSound` with 3 args read only `fadeIn` (`:271-280`, `:231-240`).
- Loop count N plays N+1 times (`audio.cpp:210-232`), so `playObjectSound`'s default of 1 plays twice.
- Fade-in ramps over the whole clip and repeats every loop (`audio.cpp:149-151`).
- Fade-out is anchored at the end of the clip, not at "now" (`audio.cpp:157`).

## This engine before the audio work

The starting point; the [roadmap](#roadmap) has what's been done since.

- No audio at all. Sound calls in `Delores/` are commented out with `-- not ported: no audio yet`: `playSound`, `playSoundAt`, `breakwhilesound`, `isSoundPlaying`, `door_sound`, `music_pool`, `ambient_sound`, `footstep_sound`, `jibber_sid`, `triggerSound`.
- `Animation.Layer.triggers` is decoded and saved, but nothing fires it.
- Native names in Zak would follow our own conventions (e.g. a `Sound` module) rather than Dinky's; that's for the API design step.

## Requirements

Derived from DeloresDev first, with TWP as a hint where DeloresDev leaves it to FMOD.

**An event table to replace FMOD.** Each sound id maps to:
1. one file, or a pool of variants picked at random per play;
2. looping or not, with explicit loop points (see [All audio is converted to MP3](#all-audio-is-converted-to-mp3)), and whether "done" ends the loop gracefully;
3. its group (`music`, `effects`, `voice`, `paused`);
4. whether it's positional.

About 99 entries, ideally generated from `Source/FMODSound/Metadata/`.

**Playback:**
- Play returns an opaque instance handle; local by default, global on request.
- Stop is abrupt; stopping a dead handle does nothing. Ending a loop gracefully is a separate operation.
- `isPlaying(handle)`, and a way for a Zak thread to wait until a handle finishes (`breakwhilesound`). The audio side must report "ended" back to the engine.
- Per-instance volume, changeable while playing (music ducking).
- Probably short fades as a replacement for FMOD's tails *(inferred; DeloresDev's own fades live in FMOD and aren't visible to scripts)*.

**Groups:**
- `music`, `effects`, `voice`, `paused` under `master`.
- Each has a saved mix volume (0..2) and a separate unsaved runtime volume, multiplied together.
- Each can be paused, resumed and stopped as a whole.
- `stopLocalSounds()` on scene exit.

**Positional sounds:**
- Attached to an object or actor; pan and volume follow the camera every frame.
- TWP's curve (full within ¼ screen, silent beyond 1.5 screens, pan over half a screen) is a reasonable default.

**Engine hooks:**
- Animation frame triggers call the actor's handler: `"step"` plays `footstep_sound` at the actor, anything else goes to `triggerSound(name)`.
- ~~Talk-blips start and end with each line, behind a setting (off by default).~~ Dropped (see [Talk-blips](#talk-blips-jibber)).
- Scene-declared music and ambience persist across scenes that share them, with suspend flags.
- `door_sound`, `pickup_sound` and object `sound` fields.
- Pause-menu music on its own group.

**Not required:**
- Voice lines and lip sync: DeloresDev has none.
- Audio in save games: scene `enter` logic restarts music and ambience (TWP does the same), and sound ids must just be deterministic.
- A duration query for scripts.
- More than a handful of channels: the scripts never come close to TWP's 32 *(inferred)*.

## Decisions

### All audio is converted to MP3

The 203 source files (144 WAV, 59 OGG, five sample rates) are converted to MP3 once, by a script, and only the MP3s ship. MP3 plays in every browser we care about (Safari, Chrome, and Firefox per [Mozilla's codec list](https://support.mozilla.org/en-US/kb/audio-and-video-firefox#w_audio-codecs)), and it's much smaller than WAV. One format and one sample rate also keep the loading code simple.

Conversion settings (`scripts/convert_sounds.py`):
- 44.1 kHz everywhere; an event is mono if all its clips are mono, otherwise stereo;
- LAME VBR quality 4 (`-q:a 4`), which sets the bitrate per file;
- the event's gain in the samples, with peaks normalized down to −1 dBFS when the gain or mixing goes over it. Encoding overshoots sharp transients (coins, the camera shutter) by up to ~10%, so −1 dBFS keeps them under full scale. Until 2026-10-29 the difference went back through the event's gain; since [phase 2 of the simplification](#simplifying-toward-twp-sound-refactor-branch) it's left out, and 21 events play up to 1.6 dB quieter than FMOD does.

**Caveat: MP3 padding and seamless loops.** MP3 encoders add silence at the start of a file and pad its end to a whole frame (about 26 ms at 44.1 kHz). One-shots don't care, but a loop that wraps at the file's edges clicks or gaps, and 23 events loop. Two ways to handle it:
- the encoder writes the exact padding into the file's header (LAME does), and the browser trims it when decoding *(unverified: which browsers honor it in `decodeAudioData`, Safari especially)*;
- the event table stores explicit loop points (`loopStart` / `loopEnd`, in seconds) and playback loops between them, ignoring the file's edges.

The second doesn't depend on the browser, and it's needed anyway: FMOD's loop regions are markers on the event's timeline, not necessarily the file's edges. So loop points belong in the event table regardless, and the padding problem goes away with them *(inferred; check against the FMOD metadata)*.

### FMOD events are baked at build time

**Decided (2026-10-14).** An FMOD event is a small multitrack timeline, not a file:
- clips at start times, with trims (`timelockedOffset`), fades, per-clip and per-track volumes;
- random containers (40 multis) and one scatterer (`ambients/town`);
- loop regions (23);
- markers that jump the playhead, some at random (16, e.g. `misc/typing`, `misc/kscum`);
- layered events: `objects/misc/break_mailbox` has 14 clips over 12 s.

Rather than play timelines at runtime, `scripts/convert_sounds.py` renders them into finished MP3s. The engine only sees variants, whether each loops, group and positional flag. The script's header has the full rules; in short:
- **One-shots** are mixed into one file.
- **An event whose only random part is one multi** gets one variant per child (footsteps, groans).
- **Other random events** get up to four renders.
- **Loops** are their loop body alone, looping over the whole file, as TWP's loops do (since 2026-10-29). What FMOD plays before the body (the fade-ins of `misc/title_hum` and `objects/misc/water_dripping`, `misc/kscum`'s random start in its song) and after it (a graceful end's tail) is left out. Until then a file kept them, with loop points around the body.
- **Music pools** (`music/town`, `music/cityhall`, `music/quickie_pal`) get one variant per track, the track as is (since 2026-10-29). Until then a loop body with a multi was rendered once per child, shuffled and concatenated, and the "loop playlist" `music/town` played its children back to back.
- **Endless random jumps** (`misc/typing`) become a 15 s take that loops as a whole.
- A multi's variants last as long as the multi's region, not the child (`vocalizations/groan`: 1.71 s for every grunt), because FMOD keeps the event playing until its timeline reaches the end, and `breakwhilesound` waits for that.

**Music variations are concatenated (decided 2026-10-14; replaced 2026-10-29 by one variant per track).** FMOD picks a random variation per loop pass; we bake them into one file in a shuffled order and loop the whole thing. Same memory as separate files, gapless, nothing at runtime; the order repeats every few minutes.

Not reproduced:
- fade curve shapes (fades are linear);
- one clip's pitch;
- spatializer distances;
- the scatterer's real timing. Its XML only has `spawnRate = 28`, read as spawns per minute with random gaps *(approximation)*.

## Elm packages

Surveyed 2026-10-14 from the package registry (`search.json`, every package whose name or summary mentions audio or sound) and the packages' own docs and source. Only two are for playing audio at all:

| Package | Latest release | Model |
|---|---|---|
| `MartinSStewart/elm-audio` | 4.0.4, July 2023 (last commit March 2024) | Declarative: an `audio : AudioData -> model -> Audio` function next to `view`, diffed against what's playing |
| `pd-andy/elm-web-audio` (the same library as `hayleigh-dot-dev/elm-web-audio`) | 2.3.0, 2019 (last commit July 2025) | A virtual Web Audio node graph, like `elm/html` for audio nodes |

The rest are music theory, JSON audio graphs or code generators.

**`elm-web-audio` is out.** Its `Property.buffer` takes the samples themselves as a `List Float`. There's no way to point a buffer source at a decoded file, so playing ~200 MP3s would mean pushing every sample through Elm.

### `elm-audio` against the requirements

How it works (`src/Audio.elm` and the README):
- The program is wrapped: `Audio.elementWithAudio` replaces `Browser.element`. `update`, `view` and `subscriptions` get an extra `AudioData` argument, and `update` returns a third value, an `AudioCmd`.
- Files load with `Audio.loadAudio : (Result LoadError Source -> msg) -> String -> AudioCmd msg`, which uses `decodeAudioData` in its JS (about 150 lines, copied into the page; two ports with fixed names, `audioPortToJS` and `audioPortFromJS`).
- A playing sound is `audioWithConfig { loop, playbackRate, startAt } source startTime`. `startTime` is a wall-clock `Time.Posix`.
- After every `update` the new `Audio` is diffed against the old one (`diffAudioState`, `Audio.elm:733`). A sound is identified by its source, start time and `startAt` (`Audio.elm:688-690`). A changed volume, loop or playback rate is sent as an update; anything no longer listed is stopped.

| Requirement | `elm-audio` |
|---|---|
| Random variants | Ours: pick the `Source` in Elm when the sound starts |
| Loop points | Yes: `LoopConfig { loopStart, loopEnd }`, which also absorbs MP3 padding |
| "done" ends a loop gracefully | Yes: change `loop` to `Nothing` while it plays (`setLoopConfig`), and it plays to the end |
| Instance handles | Ours: the model holds a list of playing sounds keyed by our own handle; the audio function renders it |
| Abrupt stop | Yes: drop it from the list |
| `isPlaying` / `breakwhilesound` | Computable in Elm, with no message from JS: `Audio.length source` plus the start time gives the end time of a non-looping sound |
| Per-instance volume, fades | Yes: `scaleVolume`, and `scaleVolumeAt` for linear ramps over time |
| Group mix and runtime volumes | Ours: multiply them into each sound's `scaleVolume` |
| Group pause | Ours, with a cost: Web Audio buffer sources can't pause, so a paused sound leaves the list and comes back with a new start time and `startAt` set to where it stopped |
| Local sounds stopped on scene exit | Ours: filter the list |
| Positional volume | Yes: `scaleVolume`, recomputed by the audio function every frame |
| **Positional pan** | **No.** There's no pan or stereo panner anywhere in the package (now added in our fork, see [Stereo pan](#stereo-pan-stereo-pan-branch-done)) |

Two more things to keep in mind:
- **It wraps the whole program.** `Main.elm` (a `Browser.element`, `Main.elm:2341`) would switch to `Audio.elementWithAudio`, and `update` would return a triple. Mechanical, but it touches every branch of `update`.
- **Wall-clock time.** Start times are `Time.Posix`. We already get one per frame from `onAnimationFrame`, so sound start times can come from the frame that starts them.

### Own ports and Web Audio

The alternative is our own JS module behind ports: commands such as `play`, `stop`, `setVolume`, `setPan`, `setLoop` and `pauseGroup`, and a `soundEnded` message back. It covers everything, including pan and real group gain nodes, but:
- it's imperative: the set of playing sounds lives in JS, and Elm only mirrors it;
- `breakwhilesound` and `isSoundPlaying` would depend on a message arriving from JS, so they couldn't be tested with `elm-test` alone;
- all of it is ours to write and keep working.

A JS library such as Howler.js would shrink the JS side (it has pan, fades, per-sound pause and end events) but adds a vendored dependency, and loop points would need its sprite feature.

### Recommendation

Use `elm-audio`, and add pan to it in a small fork: a `pan` field next to `loop` in `PlayAudioConfig`, and a `StereoPannerNode` between the source and the gain node in its JS. Offer the change upstream as a pull request.

Why: everything except pan is either in the package or follows from keeping playing sounds in our model. That model makes sound state part of the game state: `isSoundPlaying` and `breakwhilesound` become pure functions of time, testable like the rest of the engine. The fork is small and mostly in JS.

The fallback if a fork is unwanted: use `elm-audio` as it is and make positional sounds volume-only. TWP's curve fades with distance anyway, so the loss is the left/right placement.

`StereoPannerNode` is supported since Safari 14.1, Firefox 37 and Chrome 41 (MDN's browser-compat-data, `api/StereoPannerNode.json`).

**Decided (2026-10-14): use `elm-audio` unmodified and skip pan for now.** Positional sounds are volume-only. Pan can come back later through the fork described above.

**Then (2026-11-07): pan came back through the fork**, as an `Audio.pan` effect rather than a `PlayAudioConfig` field (see [Stereo pan](#stereo-pan-stereo-pan-branch-done)).

## Roadmap

Work happens on the `audio` branch. Each phase ends with a commit and a stop for review before the next one starts.

### Principles

- **Audio is output only.** The game's logic never waits on JS. Whether a sound is still playing is computed in Elm from its start time and its duration, which comes from the event table, not from the decoded file. So scripts behave the same when audio is blocked, still loading, or failed to decode, and `elm-test` can cover all of it.
- **Playing sounds live in the model.** The engine keeps a list of playing sounds, and the `audio` function renders it, the same way `view` renders the scene.
- **Zak names follow our conventions,** not Dinky's: a `Sound` namespace with snake_case functions, like `Actor` and `Thread`.

### Phase 1: asset pipeline (done)

`scripts/convert_sounds.py` (run with `make sounds`; `DELORESDEV` defaults to `../DeloresDev`) bakes the FMOD project into `Delores/Sounds/`:
- `Sounds.json`, the event table: per event path, its group, positional flag, gain in dB, and variants. Each variant has its MP3 file, exact sample count, duration, and loop points or `null`.
- 188 MP3s for 99 events, 39 MB, under folders that mirror the event paths (`objects/doors/door_open.mp3`; variants get `-1`, `-2`…).

How the FMOD timelines are baked is in [FMOD events are baked at build time](#fmod-events-are-baked-at-build-time). Re-runs are byte-identical: random choices are seeded from the event path.

Checked on the output:
- No variant is silent, and no decoded peak goes over full scale.
- Looping events have loop points:
  - `music/bathroom` loops 0–16.9 s, with its 38 s tail kept for a graceful end;
  - `objects/misc/water_dripping` loops 0.2–2.16 s, with its fade-out tail;
  - `music/town` loops its six variations back to back, 110.4 s in all, with no quiet stretch over 0.3 s at −40 dB;
  - `misc/typing` is four 15 s random takes, each looping as a whole.
- `misc/floppy_short` follows its jumps and lasts 5 s, out of an 18 s file.

`scripts/manifest.py` skips `Sounds/` for now. `Sounds.json` already indexes every MP3, so `Manifest` will only need the table, and it gets its entry in phase 2 when `Main` loads it.

**Size:** everything decoded is 699 MB of float samples (2136 s). The biggest events:

| Event | Decoded | Used by |
|---|---|---|
| `music/credits` | 141 MB | `Rooms/Ending.dinky` |
| `misc/kscum` (3 variants) | 137 MB | the radio (`Helpers/Helpers.dinky`) |
| `music/town` | 61 MB | 13 rooms' music pool |
| `music/cityhall` | 51 MB | music pool |
| `objects/ambients/creepy_ambient` | 48 MB | `Rooms/BookStore.dinky` |

So loading everything at boot is out: sounds load per scene (see [Loading](#loading)).

### Phase 2: `elm-audio` in `Main` (done)

- **Scripts:** the converter writes each variant's `channels`, and `manifest.py` lists `Sounds/Sounds.json` as `Manifest.soundTable`. MP3s stay out of the manifest.
- **`elm-audio`:** `MartinSStewart/elm-audio` 4.0.4, plus `ianmackenzie/elm-units` for `Duration`.
- **Its JS is copied to `misc/elm-audio.js`** (MIT; master at `39c7df9`, the same port protocol as 4.0.4). `game.html` calls `startAudio(app)`. Two local changes, marked `elm-adventure:` in the file:
  - the `AudioContext` resumes on the first `pointerdown`/`keydown`, since browsers create it suspended and the original never resumes it;
  - a looping sound's buffer is no longer copied when its loop fits in it. The original copies every looping buffer plus 10 s of silence when it starts, in case the loop end moves later, which would double a loop's memory while it plays (61 MB more for `music/town`). "Fits" allows one sample over (fixed in phase 6): Chromium decodes at 48 kHz, and every looping file came out up to 0.02 ms shorter than its loop end, so the exact check copied all of them anyway; Web Audio clamps such a loop end to the buffer's.
- **`Engine.Sound`:** the table's types and codec, `Sound.event`, and `Sound.smallFiles` (events under 2,000,000 decoded bytes). Tested in `tests/Test/Engine/Sound.elm`.
- **`Main`** runs on `Audio.elementWithAudio`. `update`, `view` and `subscriptions` are unchanged and ignore `AudioData`:
  - `SoundAssets` (the table plus a `LoadStatus` per MP3) lives in both `LoadingModel` and `PlayingModel`;
  - `withSoundLoads` runs after every `update`, like `withConsoleLogs`, and fetches every MP3 the model wants that it hasn't asked for: the small ones while loading, and the playing sounds' files while playing;
  - the boot waits until every small sound has loaded or failed (`soundsSettled`), and the loading count includes them;
  - a failed table or MP3 is logged as a warning and stays silent.
- **Smoke test (temporary):** `m` toggles `music/town`, `s` plays a `drop_coin` variant. They're rendered by `Main.audio` and go away in phase 3.
- **Checked in Chromium:**
  - the boot fetches the table and exactly the 136 small MP3s;
  - `m` fetches `music/town.mp3` (2.2 MB) on demand;
  - the console is clean;
  - `elm-test` (633) and the `--optimize` build pass.

  Listened to in Safari (2026-10-14): the coin plays instantly, and `music/town` loops without gaps once its padding bug was fixed (see [FMOD events are baked at build time](#fmod-events-are-baked-at-build-time)).

### Loading

Sounds load like every other asset, through `Manifest.elm` and `Engine.Assets`:
- `Manifest.sounds` lists every MP3 with its length in seconds, read by `scripts/manifest.py` from `Sounds/Sounds.json`, which the converter writes (since 2026-10-29; until then `Sounds.json` was an event table, loaded upfront with the other assets).
- `Main` keeps a `Dict String (LoadStatus Audio.Source)` of MP3s, next to `spriteSheets` and `glTextures`.
- **Small sounds upfront, big sounds on first play (decided 2026-10-14).** Since 2026-10-29 the split is by length, per file: under 4 s loads upfront, 137 files, 26 MB decoded (`Engine.Sound.preloadUnder`). Until then it was by decoded size, 2 MB per event (all its variants together):

  | | Events | Decoded |
  |---|---|---|
  | Under 2 MB | 71 | 33 MB in total |
  | 2 MB and over | 28 | 666 MB |

  - **Small events load with the loading screen,** which waits for them like the other assets. They're the ones a delay would show on (UI, footsteps, doors, pickups). A failure still doesn't block the game (below).
  - **Big events load the first time they're played.** The engine counts the sound as playing from the moment it's started, as usual. When the file arrives, `elm-audio` starts it partway in, by however long the load took, since its start time is in the past. So late music joins in sync, and game timing (`breakwhilesound`) is unaffected. These are music, ambience and long loops, where a few hundred milliseconds late doesn't matter.
  - **Why not per-scene lists:** in DeloresDev, rooms name only 50 of the 102 sounds used. Shared scripts name 56, which come to 358 MB. Music is picked by pool name in `SoundHelpers.dinky` (a room only says `music_pool = "town"`), and 15 sounds are shared between rooms. Scanning scene scripts would miss the big sounds, and lists written by hand would go out of date.
  - **Possible later:** fetch a scene's `music_pool` and `ambient_sound` while the player walks out of the previous scene, to hide the delay.
- **No unloading for now (decided 2026-10-14).** `elm-audio` keeps every decoded file until the page closes, so memory grows with each big sound the player hears; a full playthrough ends up holding most of the 666 MB. To be measured in Safari; unloading (an `elm-audio` fork) is in [Later](#later).
- Each fetch is `Audio.loadAudio (SoundReceived key) url`. That has the same shape as `Assets.fetchTexture`: a URL and a result message.
- Two differences from the other assets:
  - `Audio.loadAudio` returns an `AudioCmd`, not a `Cmd`, so it goes out through `update`'s third value. `Assets.startAll` needs an `AudioCmd` version, or a generalization that takes the batch function.
  - The fetch and decode happen inside `elm-audio`'s JS (`XMLHttpRequest` plus `decodeAudioData`). We decide what to load, when, and what a failure means, but we can't fetch the bytes with `Http` and hand them over: the package has no way to make a `Source` from bytes.
- **A sound that fails to load shouldn't stop the game,** unlike a missing texture or script. Log it and play silence. The game's logic doesn't depend on it, because lengths come from `Manifest.sounds`.

### Phase 3: `Engine.Sound`, the sound model (done)

`Engine.Sound` now holds what's playing, as an opaque `Sounds`:
- **The playing sounds**, by handle. Handles are chosen by the caller: the Zak native will allocate one in the world and return it at once (phase 4). Each sound has its event, the variant picked, global or local, the actor it's attached to, its own volume, a clock, and a loop state.
- **The volume settings:** master, a mix and a runtime volume per group, and a paused flag per group.
- **Its own random seed** for picking variants, seeded at boot from the same time as Zak's. Zak's seed lives inside its `World`, so the two stay separate.

How a sound's timing works:
- **The clock** is either `Running { since, from }` (since that wall-clock time, from that many seconds into the file) or `Held { at }` (paused). `elm-audio` recognizes a sound by its file, `since` and `from`, so only pausing and resuming change them.
- **The loop state** is `Once`, `Looping`, or `Finishing t`. `finish` only switches `Looping` to `Finishing now`: the audio loses its loop points and plays on into its tail, with no restart.
- **Position, end time and `isPlaying`** are worked out from the clock, the loop state and the table's durations, never from the browser. `prune` drops ended sounds every frame.
- **Late loads rely on `elm-audio`'s catch-up** (decided 2026-10-14): a sound whose file arrives late starts `now − since` into the file. It's only wrong if a load takes longer than the first loop pass, at least 13.6 s, which doesn't happen in practice. It's noted as a known limit in the module.

Volume and position:
- **Volume** is master × mix × runtime × the sound's volume × the event's gain × distance.
- **Distance** uses TWP's curve, checked in `audio.cpp`: full within ¼ screen width of the camera center, linear down to silence at 1.25 widths. A sound whose actor isn't in the current scene is silent but keeps playing. Only events marked positional follow distance, as with DeloresDev's `playSoundAt`.

Operations: `play` (`Result`, an error for an unknown event), `stop`, `finish`, `setVolume`, `setMixVolume`, `setGroupVolume`, `setMasterVolume`, `pauseGroup` (a sound started into a paused group starts paused), `isGroupPaused`, `stopGroup`, `stopLocal`, `isPlaying`, `prune`, `files`, `distanceVolume`, `toAudio`.

In `Main`:
- `PlayingModel.sounds` is the `Sounds`; the loaded files are now `soundAssets`.
- `withSoundLoads` loads `Sound.files`.
- `audio` is `Sound.toAudio`, with the actor's distance from the camera center in screen widths.

Debug keys, through the model, until phase 4:
- `m` starts `music/town`, or finishes it gracefully if it's playing;
- `s` plays the coin at the current actor;
- `p` pauses or resumes music, effects and voice.

Checks:
- 15 new tests in `tests/Test/Engine/Sound.elm` (648 in all).
- In Chromium, watching `elm-audio`'s port, each key sends exactly its command:
  - `m`: start, looping 0–110.4 s;
  - `p`: stop;
  - `p` again: start again 2.02 s in;
  - `m` again: loop removed on the same sound;
  - `s`: the coin at full distance volume, stopped once it has ended.
- Listened to in Safari (2026-10-14): finishing, pausing and the coin's distance all behave as expected.

### Phase 4: Zak natives (done)

**The `Sound` natives** live in `Engine.Natives.Sound` (`Engine.Sound.natives` until 2026-10-21). The set is only what scripts need now; the rest comes when a later phase needs it (decided 2026-10-14):

| Zak | DeloresDev |
|---|---|
| `Sound.define(path)` | `defineSound`: returns the path, with a warning if the table doesn't have it |
| `Sound.play(id)`, `Sound.play_global(id)` | `playSound(id[, GLOBAL])`: returns a handle |
| `Sound.play_at(id, actor)` | `playSoundAt`: a local sound attached to the actor |
| `Sound.stop(handle)` | `stopSound`: returns `nil`, so `sid = Sound.stop(sid)` clears it; a `nil` or ended handle is ignored |
| `Sound.finish(handle)` | `soundParam(uid, "done", YES)` |
| `Sound.is_playing(handle)` | `isSoundPlaying`; `false` for `nil` |

Not yet: volumes, pausing, `stopLocalSounds`, `stopAllSounds`, and the getters.

**The natives act on the game** (since 2026-10-21): the table is the game's (`Game.soundTable`, `Nothing` without one), the handle counter is in `Sounds` (`Sound.nextHandle`, shared with the interface beeps), and `play`, `stop` and `finish` change `Game.sounds` at once, at the frame's time. `is_playing` reads it, so it's `true` right after `play` and `false` right after `stop`. A play that can't start (an unknown event) logs a warning and hands back a handle that isn't playing, so nothing waits on it forever; without a table, nothing plays and nothing is warned about. `define` checks the game's table.

Until then, natives couldn't reach the game: they queued `sound_play`, `sound_stop` and `sound_finish` effects (`SoundPlay`, `SoundStop`, `SoundFinish`), and scripts read a copy of the state kept in hidden globals (`_sound_events`, `_next_sound_handle`, `_sounds_playing`, synced every frame by `Sound.syncPlaying`). See [`_sounds_playing` holds only live sounds](#_sounds_playing-holds-only-live-sounds-done) for that copy's history.

**Timing:**
- A change takes effect at the frame's own time, `lastFrameTime + dt`. The previous frame's time would start a sound about 16 ms into its file.
- **The boot asks for `Time.now` once everything has loaded** (`ReadyToPlay`), and `lastFrameTime` starts there. So a sound the boot scripts start gets a real start time; before, `lastFrameTime` began at the Unix epoch. The same time seeds Zak's and the sounds' random generators, which replaced the separate `GotRandomSeed` request (one time request in all). A JS flag (`Date.now()` at page load) was considered and rejected: it's the page-load time, off by however long loading takes, so boot-started sounds would begin that far into their files.

**Zak content:**
- **`Delores/Sounds.zak`** ports `DefineSounds.dinky`: `const Sounds = { door_open = Sound.define(...), ... }`, with names in snake_case. It has 96 of the 110 definitions: the 14 `jibber_*` talk-blips are left out, since their audio isn't in the source project and they'd only warn at every boot. `Boot.zak` includes it right after `Helpers.zak`, as `Boot.dinky:19` imports it early.
- **`Thread.wait_while_sound(sound)`** in `Shared/SoundHelpers.zak` is `breakwhilesound`.
- **PostOffice's mailbox break** is ported as the end-to-end check: `let sid = Sound.play(Sounds.break_mailbox)` and `while Sound.is_playing(sid):`, replacing the fixed three reaches.

**The debug keys are gone.**

Checks:
- 13 native tests in `tests/Test/Engine/Sound.elm` (661 in all). One checks that every native sets up cleanly: a broken native expression (`"nil"`) was caught in the browser, not by the tests, and `Zak.init` only logs that.
- Boot shows no unknown-sound warnings, so all 96 paths match the table.
- **In Chromium, breaking the mailbox:**
  - the sound loads on demand and starts at 1.3 s;
  - it's pruned at 15.3 s (14.05 s long);
  - Delores's closing line comes at 16.2 s, after her last reach.
- Listened to in Safari (2026-10-14): the mailbox break plays, and Delores reaches for as long as it lasts.

### Phase 5: engine hooks (done)

**Local sounds stop on scene exit.** The scene change in `Main` calls `Sound.stopLocal` before the old scene's `exit` runs, as DeloresDev's `_exitRoom` calls `stopLocalSounds()` (`SystemHelpers.dinky:396`). It's an engine rule, not a script call (decided 2026-10-14), so no scene change can skip it. What `exit` and `enter` start plays on, and so does anything started with `play_global`.

**Animation frame triggers call `Game.on_animation_triggered(actor, name)`** in Zak (`Shared/SystemHelpers.zak`), DeloresDev's `_triggerSound`:
- `"step"` plays the actor's `footstep_sound` at the actor; `nil` means none (DeloresDev's Ending sets it to 0);
- any other name goes to the actor's `trigger_sound(self, name)`, which ignores the names it doesn't know (`@1`, `@soundEyeDrop`: no DeloresDev script handles them either).

The name followed `_on_trigger` and `_on_actor_arrived` (decided 2026-10-14; it was `_on_animation_trigger` until 2026-10-23, `design/Event API cleanup.md`); "animation" keeps it apart from the walk-in zone triggers.

**Which frames fire** (`Engine.Animation.triggersReached`), as TWP's `Anim::update` (`scenegraph.cpp`, read from the source):
- A layer fires the trigger of the frame it moves on to, including the first frame when a loop wraps, but not the first frame of a fresh start. Hidden layers fire too; `null` doesn't.
- At most one frame per layer per engine frame, as TWP moves at most one frame per update, so a tab back from the background doesn't fire every step it skipped.
- Our frames are worked out from the time, so `Main` compares each actor's frame at the last engine frame and at this one, for actors in the current scene. An animation that replaced another since the last frame fires as a fresh start (`Actor.triggersReached`). Stand and walk run on a shared clock that started at the epoch, so one that just came in fires from its next frame on, not on the frame it shows first.
- It runs before finished animations settle, so a trigger on a non-looping animation's last frame still fires (George's `package`). What the scripts ask for is applied the next frame, as for a trigger's `trigger_enter`.

**A flat animation's own `triggers` are decoded too** (`Animation.triggers`). Only `DeloresVomit`'s `vomit_right` has any (`liquid_spill`). The converter used to keep their `NULL`s as strings, unlike a layer's; now it writes `null` for both.

**Actors (`Delores/Actors.zak`):**
- `footstep_sound`: `footstep_normal` for Delores and George, `footstep_ransome` for Ransome. Willie's walk has only `@1`, so he walks silently, as in DeloresDev.
- `trigger_sound`: Delores's eight non-positional sounds (`low_boom`, `liquid_spill`, `kick_can` and the dance ones), and `coin_flip` for the Sheriff and the Coroner and `mail_package` for George, both played at the actor. They're all ported now, even for actors not in a scene yet (decided 2026-10-14).

**Footsteps are 20 to 30 ms clicks** in the source (`FootstepNormal1.wav` is 0.030 s), not a conversion bug.

**`elm-audio` schedules every sound 50 ms late on purpose** (`withAudioOffset` in its `Audio.elm`), so a start time never lands in the past and a short click never loses its start to the late-start catch-up. Its stop takes effect at once, though (`sourceNode.stop()` in its JS). So `Sounds` keeps a sound until 50 ms past its end (`Sound.audioOffsetMs`), which is also when `is_playing` turns false. Before that fix, a footstep was dropped about 33 ms after its start, before `elm-audio` had played it: Delores's steps were silent in Safari and Chrome, and every other sound lost its last 50 ms.

Checks:
- New tests for `triggersReached`, and for actors switching animations (673 in all).
- **In Chromium** (the audio port's `startSound`/`stopSound` messages):
  - Delores walking plays a footstep about every 400 ms, each stopped 44 to 48 ms after its scheduled start, after the click has played;
  - in the PostOffice, George plays his steps and his `package` sounds;
  - leaving it stops a local ambience and George's sound in progress at the scene change, and nothing more plays from him.

### Phase 6: game content (done)

Planned and decided 2026-10-14: music and ambience through a scene-entry hook, then the system sounds (doors, pickup, interface beeps), then the commented-out calls in ported code, one commit per file. Sounds whose code isn't ported yet stay with their features: the neon and Diner sign loops (light switching), the valve and hydrant scrapes (loosen and tighten), the radio's `water_pour` and `kscum_music`, the letter's `mailbox_drop`.

**Music and ambience (done).**
- **`Game.on_entered_scene(scene)`** (`Delores/Boot.zak`, `_on_enter_scene` until 2026-10-23) is DeloresDev's `_enterRoom` stage 2, called as TWP's `enteredRoom`: `Engine.Scene.runEnter` runs the scene's `enter`, then this, each as a scene-owned thread (the two used to be one: `_on_enter_scene` called `enter` itself, until exit got the same shape, 2026-10-22). It starts the scene's `music_pool` and `ambient_sound`, and stops the ambience if the scene has none. Future entry logic (closeups, `enter_at_time`) goes there too.
- **`Shared/SoundHelpers.zak`** ports `startMusicPool`, `startAmbient` and `stopAmbient`, and the five pools. Both play global, so the town music and a shared ambience carry on across scenes. The rest of `SoundHelpers.dinky` (`playMusic`, `playRoomMusic` ducking, the suspend flags) comes with the scenes that use it (decided 2026-10-14).
- The five ported scenes set `music_pool = "town"`; the Diner and PostOffice use `ambient_inside`, the streets `ambient_town`.
- Checked in Chromium: the town music starts once its file has loaded on demand, and keeps playing from the Diner to MainStreet; the inside ambience stops there and the town one starts.

**System sounds (done).**
- **Doors:** `base_door`'s open and close play the door's `door_sound` (`{ open = ..., close = ... }`), else `door_open`/`door_close`; DeloresDev's close falls back to the open sound, a bug not copied. The AStreet and PostOffice doors have sliding-door sounds.
- **Pickups:** `pickup_object(object, actor, silent)` plays `pickup` unless `silent`; the boot's pickups are silent, as `Boot.dinky:145-146`'s. `pickup_sound` isn't ported: no item sets one.
- **Interface beeps** (DeloresDev's `hover_beep`, on by default): `hover_object` when the hover text moves to another object (hovering, or dragging an item over a target), or comes back after the mouse left one; `open_verb_menu` when the verb pop-up opens. The hover text and the pop-up are Elm's, so `Main` plays them itself (`playInterfaceSound`):
  - its handle comes from the scripts' counter (`Sound.nextHandle`), so the two never share one;
  - it starts at the last frame's time, between two frames: `elm-audio`'s 50 ms offset still puts that in the future, so it plays whole;
  - it isn't queued as a change, since a pending change holds back the click that usually follows a mouse move.
- There's no setting to turn the beeps off yet; that waits for an options screen ([Later](#later)).
- Checked in Chromium: one beep entering Sandy and none for moving over her again, one entering the menu board, the pop-up's own beep, and the Diner door's open sound.

**The commented-out calls (done),** each checked in Chromium (the audio port, or the sources Web Audio starts):
- **Diner:** the grill's `sizzle_loop` at `daveSpot2` and the `hotdog_machine` loop on entry, and `sizzle_flare_up` on each flare-up. Leaving stops both loops.
- **AStreet:** `quiet_glitch` in the phone's and Willie's flashbacks, and the trash can's `trash_fire` loop. DeloresDev plays the fire from the trash can's `stateChange` hook, which isn't ported; here `enter` plays it where it sets the can burning, without the light.
- **Alleyway:** `flicker_fluorescent` each time the neon flickers on, and the valve's `groan`, waited on (`Thread.wait_while_sound`).
- **MainStreet:** the hydrant's `water_dripping` loop on entry while it leaks, `water_fill_glass`, and `quiet_glitch` in the green hydrant's flashback.
- **Inventory:** the camera's `take_photo`, `toss_trash` at the trash, and drinking from the glass: `drinking`, waited on before the 5.5 s pause (DeloresDev does both), then `vomit`. The vomit's `liquid_spill` plays through the animation trigger (phase 5).
- No `-- not ported: no audio yet` is left in `Delores/`. The puzzle chart's photo node no longer misses its sound.

**The music starts at 25% volume** (`Sound.defaultMusicVolume`, decided 2026-10-14): at full volume it covered everything else. It's the `music` group's mix volume, which DeloresDev's options slider sets, so a slider would replace it; `paused` follows it, as there. The FMOD project's music bus is at 0 dB, and DeloresDev's default mix is in its engine. Checked in Chromium: `music/town` reaches `elm-audio` at 0.287 (0.25 × its +1.2 dB gain).

**Found on the way:** our `elm-audio` loop patch compared the loop end with the decoded buffer exactly, and Chromium's 48 kHz decoding made every looping file up to 0.02 ms shorter, so each loop was still copied with 10 s of silence (see phase 2's patch note, now with a one-sample tolerance).

### `_sounds_playing` holds only live sounds (done)

**The problem.** `Sound.is_playing` reads `_sounds_playing` (phase 4), which gained a key for every sound ever played: handles only count up, and Zak couldn't remove a key (setting `nil` keeps it). Footsteps alone add thousands per hour. Zak has no garbage collection, so nothing reclaimed them, and once save games exist they'd carry the dead entries too.

**Elm already owns the truth.** `PlayingModel.sounds` holds the playing sounds by handle and prunes ended ones every frame. `_sounds_playing` is only a read-only copy for scripts, the way `Actor.refreshLiveState` copies actor state. Natives can't read `PlayingModel` themselves: they only get the Zak `World` and their arguments.

**Why the `refreshLiveState` approach isn't enough on its own.** Actors are a fixed set of tables: `stampActor` overwrites fields that are always there, and reuses its point tables. Live sounds are a set whose members keep changing, so copying it into Zak leaves two choices:
- reuse one table, and drop ended handles from it, which needs key removal;
- build a fresh table each frame, which leaks one heap cell per frame instead of one key per sound.

**Recycling handles** to keep the table small isn't an option either: a script still holding an old handle would see `is_playing` turn `true` when its number goes to a new sound. Handles that only count up are what make a stale handle safe.

**The ways out** (listed 2026-10-15):
1. **Key removal in elm-zak** (chosen): a host-side `Zak.removeField`, and `Table.remove` for scripts.
2. **Copy into a plain value, not a table:** each frame Elm writes the live handles into a String global, and `is_playing` searches it. Strings take no heap cell, so nothing leaks and elm-zak doesn't change. It works, but it's a hack.
3. **Host data natives can read:** the `World` carries host state that natives read directly, so `is_playing` asks Elm's sounds with no copy at all. The cleanest version, but an elm-zak API design question for its API cleanup, not a quick fix.

**Done (2026-10-15):**
- **elm-zak** (`dev`, 2a63396): `Table.remove(table, name)` returns `true` if the field was there and `false` if not, like `Array.remove`; `Zak.removeField` is the host's counterpart of `setField`. Lua's rule (assigning `nil` removes) doesn't fit Zak, where reading a missing field is an error, and Squirrel's `delete` would be a new keyword.
- **`Sound.markStopped` removes the key** (`Sound.stop`, a play that can't start).
- **`Sound.syncPlaying` checks every key, every frame,** and keeps one only while `Sounds` plays it or a `SoundPlay` in `pendingChanges` will start it (`Main.queuedSoundHandles`). The previous version only cleared the handles that left `Sounds` during the frame, so a handle in neither list kept its `true` forever: a local sound started and stopped by a scene change in one frame, or a play dropped when a failed scene change replaces the queue. No script was found doing either, but they'd be the keys that never go away. It only ever removes, so a handle `stop` took out can't come back.
- **Interface beeps no longer add keys:** they never set one, and ending used to set `false`.

Not done: the "synced up to" refinement (Elm sets the last handle it has seen, and `is_playing` counts every later handle as playing, so `play` writes nothing). It would only save `play` one write.

Checks:
- 6 new or updated tests in `tests/Test/Engine/Sound.elm` (696 in all).
- **In Chromium, in the PostOffice** (a temporary thread logging the keys every second): music and ambience (1, 2) stay; George's footsteps and `package` sounds come and go; the mailbox's break (32) stays for its 14 s while Delores reaches, then goes, and she turns and walks forward as before. 66 handles were handed out, and the table never held more than five.

### Simplifying toward TWP (sound-refactor branch)

`Engine.Sound` grew out of the FMOD project: event variants, loop points, gains, a positional flag, four buses with three layers of volume, pausing, and loops finished gracefully. TWP's engine has none of it (`engines/twp/audio.cpp`, `soundlib.cpp`): a sound is one file, looping is chosen by the call (`loopSound(s, times)` loops the whole file), scripts pick at random (`randomfrom`), a sound attached to an object always follows distance, and each category (music, sound, talkie) has one mix volume. Maniac's sounds are single files too. So the model follows TWP's (decided 2026-10-29), in four phases:

1. **Dead code** (done 2026-10-29). Gone: pausing (`pauseGroup`, the `Held` clock), `finish` and the `Sound.finish` native, which no script called, the master, runtime and per-sound volumes, `stopGroup`, and the `voice` and `paused` groups. `music/pause_music`, the only `paused` event and never played, is in the music group now: DeloresDev keeps that bus at the music's volume. What's left of the volumes is one mix volume per group, music and effects, which the options dialog sets.
2. **The converter bakes the FMOD extras in** (done 2026-10-29): each event's gain goes into the samples, and a loop is cut to its loop body, so a loop is always the whole file; the engine has no loop points and no gain left. Where the gain or the source went past −1 dBFS, the event stays under it, 0.03 to 1.6 dB quieter than FMOD plays it: the music (town −1.2, cityhall −1.0, quickie_pal −1.3, vista −1.45, bathroom −1.05, credits −1.6, the title stabs −1.15) and a few loud effects (the coin, the photo, the mailbox breaking, a door closing, the jail door, …). The fade-ins dropped with what's before a loop (the title hum's 1 s, the hydrant's dripping's 0.2 s) come back with phase 3's loop natives, which take a fade-in as TWP's `loopSound(sound, times, fadeInTime)` does (decided 2026-10-29). KSCUM is one file now, its three variants having differed only in where the song started; its random start waits for a start offset, which Maniac needs too (`SeekMIDIPosition`).
3. **The call decides** (done 2026-10-29), as TWP's natives do. The table no longer says an event's group, whether it's positional or whether it loops: each script call does (table below), and `Engine.Sound.Request` carries it. `play_at` always follows distance (decided 2026-10-29): 17 calls on sounds FMOD didn't mark positional now fade with it. `global` and `stopLocal` stay (decided 2026-10-29): TWP's rooms stop their own sounds in `exit`, which every scene would need here; music is global, and so is `loop_global`, for the ambience (Maniac's alarm is one). TWP's `loopTimes` isn't ported, as no script loops a sound a set number of times. Every call was checked against the old table's flags (64 direct calls, plus the pools, the ambiences, the doors, the footsteps and the animation triggers): 3 `Sound.play` became `Sound.loop` (typing, plant snapping, the title hum with its 1 s fade-in), `learn_clue` became `play_music`, and 10 `play_at` became `loop_at` (the hydrant's dripping with its 0.2 s fade-in). Swapped with "one file per sound" (decided 2026-10-29): that phase drops the table, which still said all of this.
4. **One file per sound** (done 2026-10-29). A sound id is its MP3's path under `Sounds/` (`Sound.define("objects/doors/door_open.mp3")`), as TWP's `defineSound("DoorOpen.wav")` names a file. Where FMOD picked among variants, `Sounds.zak`'s field is a list, one id per variant, and the script playing it picks one with `Random.pick`, as TWP's scripts do with `randomfrom`: 13 call sites, the music pools (`start_music_pool`), the footsteps (`footstep_sound` is a list, picked in `Game.on_animation_triggered`) and Delores's dance triggers. The converter writes `Sounds.json` as a flat list of each MP3's length, which `scripts/manifest.py` compiles into `Manifest.sounds` (decided 2026-10-29: no ffprobe in the build, nothing to load at runtime). Gone: the event table, its codec and loading in `Main`, every "no table" case, the engine's random seed, and `Event`/`Variant`/`SoundTable`. A game without a sound it plays now logs a warning, where a game without a table used to play silently.

| Zak | TWP | Group | Loops | Follows distance | Survives leaving the scene |
|---|---|---|---|---|---|
| `Sound.play(s)` | `playSound` | effects | no | no | no |
| `Sound.loop(s[, fade_in])` | `loopSound` | effects | yes | no | no |
| `Sound.play_at(s, actor)` | `playObjectSound` | effects | no | yes | no |
| `Sound.loop_at(s, actor[, fade_in])` | `loopObjectSound` | effects | yes | yes | no |
| `Sound.play_music(s)` | `playMusic` | music | no | no | yes |
| `Sound.loop_music(s[, fade_in])` | `loopMusic` | music | yes | no | yes |
| `Sound.loop_global(s[, fade_in])` | DeloresDev's `playSound(s, GLOBAL)` | effects | yes | no | yes |

`fade_in` is in seconds, as TWP's `fadeInTime`. `Sound.define`, `Sound.stop` and `Sound.is_playing` are as before; `Sound.play_global` is gone.

### Stereo pan (stereo-pan branch, done)

Sounds played at an actor (`Sound.play_at`, `Sound.loop_at`) pan with the actor's place on screen, as TWP's do (`audio.cpp:185`): `clamp((x − cameraX) / (width / 2), −1, 1)`, fully to one side half a screen's width from the camera center. Footsteps, coin flips and the rest lean toward whoever makes them, with no change to the scripts (done 2026-11-07).

- **The `elm-audio` fork:** `Audio.pan`, on the `stereo-pan` branch of our fork, `passiomatic/elm-audio`, checked out next to this repo at `../elm-audio`. `elm.json` takes its `src/` as a source directory in place of the 4.0.4 package, the way it takes `../elm-zak/src`, so a build needs that checkout on that branch. The branch isn't pushed or offered upstream yet: the game uses it first. `design/elm-audio Pan Proposal.md` is the write-up for the package's author.
- **An effect, not a config field:** `Audio.pan` sits next to `scaleVolume`, so it's a minor version upstream and applies to a `group` too. Nested pans add up, and the sum is clamped once, when it's sent to JS.
- **`misc/elm-audio.js`** is the branch's `audio.js`, with our two `elm-adventure:` changes kept: each sound gets a `StereoPannerNode` after its gain node, and a `setPan` action moves it while the sound plays.
- **`Engine.Sound`:** `distancePan` next to `distanceVolume`, with `fullPanAt` at half a screen width. `toAudio` pans a sound attached to an actor in the current scene; every other sound stays centered.
- **Checked in Chromium**, in the Nickel: walking Delores left, her footsteps start at pans down to −0.23, and walking right up to +0.13, since the camera follows her and keeps her near the center. Each footstep's pan follows her while it plays (`setPan` every frame). Sounds not played at an actor start at 0, there's one panner per sound, and no console errors.

### Later

- **Pause menu:** pausing sounds (gone in the simplification's phase 1; TWP has none), `pause_music`, and saving the volume settings, and the `hover_beep` toggle (the interface beeps are always on until then). This waits until the engine has a pause screen.
- **Unloading sounds:** an `elm-audio` change that frees a decoded file, if memory measured in Safari calls for it (see [Loading](#loading)). It would go in the pan fork, `../elm-audio`.

## Open questions

- **Simplify the sound model once every scene is ported** (decided 2026-10-16; started early, see [Simplifying toward TWP](#simplifying-toward-twp-sound-refactor-branch)). Sounds, groups, mix volume, runtime volume and music pools have grown into more concepts than the game seems to need. Rather than add more now, wait until all the scenes are ported, so the whole picture of what the game really uses is known, then simplify. For music pools, TWP's scripts are one model to start from ([TWP's music](#music)). Known gap meanwhile: scripts can't change a sound's volume (`Engine.Sound.setVolume`/`setGroupVolume` exist but no native exposes them), so `play_room_music` (the Bathroom) stops the pool's music and restarts it instead of muting it, and the radios' music muting (`playRadio`'s `soundVolume("music", 0.0)`) isn't ported.

Otherwise none. The missing talk-blip audio was one, until talk-blips were dropped (see [Talk-blips](#talk-blips-jibber)), and so was `_sounds_playing`'s growth, until [it was fixed](#_sounds_playing-holds-only-live-sounds-done).
