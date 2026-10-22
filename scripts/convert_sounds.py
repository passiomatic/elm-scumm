"""Bakes DeloresDev's FMOD Studio project (`Source/FMODSound/`: the
`Metadata/` XML plus the raw `Assets/`) into MP3s and an event table the
engine can play without FMOD. See design/Sounds.md ("All audio is
converted to MP3", "Roadmap > Phase 1").

An FMOD event is a small multitrack timeline: clips at start times, with
trims, fades and volumes, random containers ("multis"), a scatterer,
loop regions and markers that jump the playhead, some of them at random.
All of that is rendered here, at build time, so the engine only ever
sees, per event:

  - its group (`music`, `effects`, `paused`, `voice`), whether it's
    positional (a Spatializer effect), and a gain in dB (the event's
    master fader);
  - one or more variants, picked at random per play, each a finished MP3
    with its channel count, exact length and, for loops, its loop points
    (channels and length give the engine its decoded size).

How each shape is rendered:

  - The playhead is simulated from 0: markers jump it (at random when
    they have a trigger probability), loop regions send it back. A run
    either reaches the end of the content (a one-shot), reaches a loop
    region's end (a loop: everything before it, then the loop body, then
    the tail after it for a graceful "done" end), or neither within
    TAKE_SECONDS (endless random jumps, e.g. `misc/typing`): that run is
    kept as a "take" that loops as a whole.
  - An event whose only random part is one multi gets one variant per
    child (footsteps, groans, `music/learn_clue`'s tubes).
  - Other random events get RANDOM_RENDERS renders, duplicates dropped.
  - A loop body with a multi in it is rendered once per child, in a
    shuffled order, and concatenated, so each pass plays a different
    variation, as FMOD picks one per pass (`music/cityhall`). A "loop
    playlist" multi (`music/town`) plays its children back to back
    instead, each at its own length. A loop body
    with a scatterer is rendered SCATTER_PASSES times.
  - Loop regions with a `done` condition always loop: the engine's
    "finish" turns looping off, and the tail plays out.

Not reproduced: fade curve shapes (fades are linear), clip pitch (one
clip), the scatterer's real spawn timing (approximated, see
`scatter_spawns`), and spatializer distances.

Random choices are seeded from the event's path, so a re-run writes
identical files.

Usage: python3 scripts/convert_sounds.py path/to/FMODSound OutputFolder
       e.g. python3 scripts/convert_sounds.py ../DeloresDev/Source/FMODSound Delores/Sounds
"""

import json
import pathlib
import random
import subprocess
import sys
import xml.etree.ElementTree as ET
from collections import OrderedDict

import numpy as np

RATE = 44100
TAKE_SECONDS = 15.0
RANDOM_RENDERS = 4
SCATTER_PASSES = 4
MP3_QUALITY = "4"  # LAME VBR quality, 0 (best) .. 9
# -1 dBFS: encoding overshoots sharp transients (coins, the camera
# shutter) by up to ~10%.
PEAK = 0.89


# --- FMOD metadata ---------------------------------------------------------


class Project:
    """Every object of every Metadata/*.xml file, by id. Ids are global
    across files: an event's file points at audio files, groups and
    presets that live in other folders."""

    def __init__(self, metadata_dir):
        self.objects = {}
        self.event_files = []
        for path in sorted(metadata_dir.rglob("*.xml")):
            root = ET.parse(path).getroot()
            ids = []
            for obj in root:
                self.objects[obj.get("id")] = obj
                ids.append(obj.get("id"))
            if path.parent.name == "Event":
                self.event_files.append(ids)

    def get(self, obj_id):
        return self.objects.get(obj_id)


def prop(obj, name, default=None):
    value = obj.find(f"property[@name='{name}']/value")
    return value.text if value is not None else default


def fprop(obj, name, default=0.0):
    return float(prop(obj, name, default))


def rel(obj, name):
    return [d.text for d in obj.findall(f"relationship[@name='{name}']/destination")]


def event_path(project, event):
    parts = [prop(event, "name")]
    folder = rel(event, "folder")
    while folder:
        obj = project.get(folder[0])
        if obj is None or obj.get("class") != "EventFolder":
            break
        parts.append(prop(obj, "name"))
        folder = rel(obj, "folder")
    return "event:/" + "/".join(reversed(parts))


def event_group(project, event):
    mixer_input = project.get(rel(event, "mixerInput")[0])
    output = rel(mixer_input, "output")
    return prop(project.get(output[0]), "name") if output else "master"


def is_positional(project, ids):
    for obj_id in ids:
        obj = project.get(obj_id)
        if obj.get("class") == "SpatialiserEffect":
            return True
        if obj.get("class") == "ProxyEffect":
            preset = project.get(rel(obj, "preset")[0])
            effects = [project.get(e).get("class") for e in rel(preset, "effect")]
            if "SpatialiserEffect" in effects:
                return True
    return False


# --- Timeline model --------------------------------------------------------


class Clip:
    """A sound on the timeline: a SingleSound (`file` set), a MultiSound
    (`children` set) or a SoundScatterer (`scatter` set)."""

    def __init__(self, start, length, offset, volume_db, fade_in, fade_out, file=None, children=None, scatter=None, is_async=False, is_playlist=False):
        self.start = start
        self.length = length
        self.offset = offset
        self.volume_db = volume_db
        self.fade_in = fade_in
        self.fade_out = fade_out
        self.file = file
        self.children = children
        self.scatter = scatter
        self.is_async = is_async
        self.is_playlist = is_playlist


def fade_span(project, curve_ids):
    """A FadeCurve's (start, end) in timeline seconds, or None."""
    if not curve_ids:
        return None
    curve = project.get(curve_ids[0])
    start = project.get(rel(curve, "startPoint")[0])
    end = project.get(rel(curve, "endPoint")[0])
    return (fprop(start, "position"), fprop(end, "position"))


def read_clip(project, obj, assets, track_db):
    cls = obj.get("class")
    start = fprop(obj, "start")
    length = prop(obj, "length")
    offset = fprop(obj, "timelockedOffset")
    volume_db = fprop(obj, "volume") + track_db
    fade_in = fade_span(project, rel(obj, "fadeInCurve"))
    fade_out = fade_span(project, rel(obj, "fadeOutCurve"))

    if cls == "SingleSound":
        audio_file = project.get(rel(obj, "audioFile")[0])
        file = assets / prop(audio_file, "assetPath")
        return Clip(start, float(length) if length else None, offset, volume_db, fade_in, fade_out, file=file)

    if cls == "MultiSound":
        children = [read_clip(project, project.get(c), assets, 0.0) for c in rel(obj, "sounds")]
        is_async = prop(obj, "isAsync") == "true"
        # FMOD's "loop playlist": the multi plays its entries back to back.
        is_playlist = prop(obj, "looping") == "true"
        return Clip(
            start, float(length) if length else None, offset, volume_db, fade_in, fade_out,
            children=children, is_async=is_async, is_playlist=is_playlist,
        )

    if cls == "SoundScatterer":
        inner = [read_clip(project, project.get(c), assets, 0.0) for c in rel(obj, "sound")]
        scatter = {
            "spawn_rate": fprop(obj, "spawnRate"),
            "volume_randomization": fprop(obj, "volumeRandomization"),
            "sound": inner[0],
        }
        return Clip(start, float(length) if length else None, offset, volume_db, fade_in, fade_out, scatter=scatter)

    raise ValueError(f"unknown clip class {cls}")


class Event:
    def __init__(self, project, ids, assets):
        objects = [project.get(i) for i in ids]
        event = next(o for o in objects if o.get("class") == "Event")
        self.path = event_path(project, event)
        self.group = event_group(project, event)
        self.positional = is_positional(project, ids)

        master = next((o for o in objects if o.get("class") == "EventMixerMaster"), None)
        self.gain_db = fprop(master, "volume") if master is not None else 0.0

        self.clips = []
        for track_id in rel(event, "groupTracks"):
            track = project.get(track_id)
            mixer_group = project.get(rel(track, "mixerGroup")[0])
            track_db = fprop(mixer_group, "volume")
            for module_id in rel(track, "modules"):
                self.clips.append(read_clip(project, project.get(module_id), assets, track_db))

        timeline_id = rel(event, "timeline")[0]
        on_timeline = [o for o in objects if rel(o, "timeline") == [timeline_id]]

        self.loop = None
        for o in on_timeline:
            if o.get("class") == "LoopRegion":
                start = fprop(o, "position")
                self.loop = (start, start + fprop(o, "length"))

        # Jumps: (position, probability 0..1, destination position).
        # TransitionRegions only fire when `done` is set; the engine's
        # graceful finish plays the tail after the loop instead.
        self.jumps = []
        for o in on_timeline:
            if o.get("class") == "TransitionMarker":
                destination = project.get(rel(o, "destination")[0])
                probability = fprop(o, "triggerProbability", 100.0) / 100.0
                if prop(o, "triggerProbabilityEnabled") != "true":
                    probability = 1.0
                self.jumps.append((fprop(o, "position"), probability, fprop(destination, "position")))
        # Markers at the same spot: least likely first, so 33% / 50% /
        # always reads as an even three-way pick.
        self.jumps.sort(key=lambda j: (j[0], j[1]))

    def content_end(self, sources):
        """Where the timeline stops: its last clip or its last jump,
        whichever is later (`misc/typing` jumps back after its keystroke
        has ended)."""
        clips_end = max(clip.start + clip_length(clip, sources) for clip in self.clips)
        return max([clips_end] + [at for at, _, _ in self.jumps])

    def is_random(self):
        return bool(any(clip.children or clip.scatter for clip in self.clips) or any(p < 1.0 for _, p, _ in self.jumps))


# --- Audio sources ---------------------------------------------------------


class Sources:
    """Decoded source files, float32 (frames, channels) at RATE."""

    def __init__(self):
        self.cache = {}

    def get(self, path):
        if path not in self.cache:
            channels = probe_channels(path)
            raw = subprocess.run(
                ["ffmpeg", "-v", "error", "-i", str(path), "-f", "f32le", "-ar", str(RATE), "-ac", str(channels), "-"],
                check=True,
                capture_output=True,
            ).stdout
            self.cache[path] = np.frombuffer(raw, dtype=np.float32).reshape(-1, channels)
        return self.cache[path]


def probe_channels(path):
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries", "stream=channels", "-of", "csv=p=0", str(path)],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    return int(out.strip())


def clip_length(clip, sources):
    if clip.length is not None:
        return clip.length
    if clip.file is not None:
        return len(sources.get(clip.file)) / RATE - clip.offset
    if clip.children:
        return max(clip_length(c, sources) for c in clip.children)
    return clip_length(clip.scatter["sound"], sources)


def event_channels(event, sources):
    def files(clip):
        if clip.file is not None:
            yield clip.file
        for child in clip.children or []:
            yield from files(child)
        if clip.scatter:
            yield from files(clip.scatter["sound"])

    return max(sources.get(f).shape[1] for clip in event.clips for f in files(clip))


# --- Rendering -------------------------------------------------------------


def db_to_gain(db):
    return 10.0 ** (db / 20.0)


def mix_into(buffer, audio, at_frame):
    """Adds `audio` into `buffer` from `at_frame`, cutting whatever falls
    outside it. Mono goes to every channel."""
    if at_frame >= len(buffer) or at_frame + len(audio) <= 0:
        return
    if at_frame < 0:
        audio = audio[-at_frame:]
        at_frame = 0
    audio = audio[: len(buffer) - at_frame]
    if audio.shape[1] < buffer.shape[1]:
        audio = np.repeat(audio, buffer.shape[1], axis=1)
    buffer[at_frame:at_frame + len(audio)] += audio


def apply_fades(audio, clip_start, fade_in, fade_out):
    """Linear fades; spans are in timeline seconds, `audio` starts at
    `clip_start`."""
    times = clip_start + np.arange(len(audio)) / RATE
    gain = np.ones(len(audio), dtype=np.float32)
    if fade_in:
        a, b = fade_in
        gain *= np.clip((times - a) / max(b - a, 1e-6), 0.0, 1.0)
    if fade_out:
        a, b = fade_out
        gain *= np.clip((b - times) / max(b - a, 1e-6), 0.0, 1.0)
    return audio * gain[:, None]


def single_audio(clip, sources, start, length=None):
    """A SingleSound's samples from its trim offset, with its volume and
    fades, as placed at timeline second `start`."""
    data = sources.get(clip.file)
    first = int(round(clip.offset * RATE))
    count = clip_length(clip, sources) if length is None else length
    audio = data[first:first + int(round(count * RATE))] * db_to_gain(clip.volume_db)
    return apply_fades(audio, start, clip.fade_in, clip.fade_out)


def scatter_spawns(scatter, length, rng):
    """Spawn times within `length` seconds. The XML only has
    `spawnRate`, no interval, so it's read as spawns per minute with
    uniformly random gaps (an approximation, see design/Sounds.md)."""
    mean_gap = 60.0 / max(scatter["spawn_rate"], 1e-6)
    times = []
    t = rng.uniform(0.0, mean_gap)
    while t < length:
        times.append(t)
        t += rng.uniform(0.5 * mean_gap, 1.5 * mean_gap)
    return times


def render_span(event, sources, channels, a, b, rng, picks):
    """The timeline from second `a` to `b`, as samples. `picks` maps a
    multi to the child to use (shared across one loop pass); a multi not
    in it picks at random."""
    buffer = np.zeros((int(round((b - a) * RATE)), channels), dtype=np.float32)

    for clip in event.clips:
        start = clip.start
        if clip.file is not None:
            mix_into(buffer, single_audio(clip, sources, start), int(round((start - a) * RATE)))

        elif clip.children:
            child = picks.get(id(clip)) or rng.choice(clip.children)
            length = None if clip.is_async or clip.length is None else min(clip.length, clip_length(child, sources))
            audio = single_audio(child, sources, start, length) * db_to_gain(clip.volume_db)
            audio = apply_fades(audio, start, clip.fade_in, clip.fade_out)
            mix_into(buffer, audio, int(round((start - a) * RATE)))

        elif clip.scatter:
            span_start = max(start, a)
            span_end = min(start + clip_length(clip, sources), b)
            sound = clip.scatter["sound"]
            for t in scatter_spawns(clip.scatter, span_end - span_start, rng):
                child = rng.choice(sound.children) if sound.children else sound
                volume = db_to_gain(clip.volume_db + rng.uniform(clip.scatter["volume_randomization"], 0.0))
                audio = single_audio(child, sources, span_start + t) * volume
                mix_into(buffer, audio, int(round((span_start + t - a) * RATE)))

    return buffer


def simulate(event, end, rng):
    """Walks the playhead from 0. Returns (segments, kind): `segments` is
    the list of (from, to) timeline spans played, `kind` is "end" (the
    content ran out), "loop" (the last segment ends at the loop region's
    end) or "take" (still jumping after TAKE_SECONDS)."""
    segments = []
    position = 0.0
    played = 0.0
    inclusive = True
    while True:
        stops = [j for j in event.jumps if (j[0] >= position if inclusive else j[0] > position) and j[0] <= end]
        loop_end = event.loop[1] if event.loop and event.loop[1] > position else None

        jumped = False
        for at, probability, destination in stops:
            if loop_end is not None and at >= loop_end:
                break
            if rng.random() < probability:
                segments.append((position, at))
                played += at - position
                position, inclusive, jumped = destination, False, True
                break
        if jumped:
            if played > TAKE_SECONDS:
                return segments, "take"
            continue

        if loop_end is not None:
            segments.append((position, loop_end))
            return segments, "loop"
        segments.append((position, end))
        return segments, "end"


def render_segments(event, sources, channels, segments, rng, picks):
    parts = [render_span(event, sources, channels, a, b, rng, picks) for a, b in segments if b > a]
    return np.concatenate(parts) if parts else np.zeros((0, channels), dtype=np.float32)


def loop_multis(event):
    loop_start, loop_end = event.loop
    return [c for c in event.clips if c.children and c.start < loop_end and c.start + (c.length or 0) > loop_start]


def playlist_entry(multi, child, sources, channels):
    """One entry of a playlist multi, at its own length."""
    audio = single_audio(child, sources, 0.0) * db_to_gain(multi.volume_db)
    buffer = np.zeros((len(audio), channels), dtype=np.float32)
    mix_into(buffer, audio, 0)
    return buffer


def loop_body(event, sources, channels, rng):
    """The loop region's audio. One pass per child of the loop's multi,
    shuffled, or SCATTER_PASSES passes for a scatterer; otherwise one.

    A playlist multi alone on its timeline (`music/town`) is the
    exception: its entries play back to back at their own lengths
    (12.8 to 28.8 s), not one per region pass, which would pad the
    shorter ones with silence up to the region's end."""
    loop_start, loop_end = event.loop
    multis = loop_multis(event)
    if multis:
        multi = max(multis, key=lambda m: len(m.children))
        order = list(multi.children)
        rng.shuffle(order)
        if multi.is_playlist and len(event.clips) == 1:
            return np.concatenate([playlist_entry(multi, child, sources, channels) for child in order])
        passes = [{id(multi): child} for child in order]
    elif any(c.scatter for c in event.clips):
        passes = [{} for _ in range(SCATTER_PASSES)]
    else:
        passes = [{}]
    return np.concatenate([render_span(event, sources, channels, loop_start, loop_end, rng, picks) for picks in passes])


def render_run(event, sources, channels, rng, picks):
    """One variant: (samples, loop) where loop is (start, end) seconds in
    the samples, or None."""
    end = event.content_end(sources)
    segments, kind = simulate(event, end, rng)

    if kind == "end":
        return render_segments(event, sources, channels, segments, rng, picks), None

    if kind == "take":
        audio = render_segments(event, sources, channels, segments, rng, picks)
        return audio, (0.0, len(audio) / RATE)

    # A loop: what's played before the loop's first wrap, the loop body,
    # then the tail after it. A run that enters the region from its start
    # leaves the first pass to the body; one that jumps into its middle
    # (`misc/kscum`) plays up to the region's end first.
    loop_start, loop_end = event.loop
    *before, (last_from, _) = segments
    before.append((last_from, loop_start) if last_from <= loop_start else (last_from, loop_end))
    intro = render_segments(event, sources, channels, before, rng, picks)
    body = loop_body(event, sources, channels, rng)
    tail = render_span(event, sources, channels, loop_end, max(end, loop_end), rng, picks)
    audio = np.concatenate([intro, body, tail])
    start = len(intro) / RATE
    return audio, (start, start + len(body) / RATE)


def render_event(event, sources):
    """Every variant of an event, as a list of (samples, loop)."""
    channels = event_channels(event, sources)
    rng = random.Random(event.path)

    multis = [clip for clip in event.clips if clip.children]
    only_one_multi = all(
        [
            len(multis) == 1,
            not any(clip.scatter for clip in event.clips),
            not any(p < 1.0 for _, p, _ in event.jumps),
            event.loop is None,
        ]
    )
    if only_one_multi:
        return [render_run(event, sources, channels, rng, {id(multis[0]): child}) for child in multis[0].children]

    if not event.is_random() or event.loop is not None and not any(p < 1.0 for _, p, _ in event.jumps):
        return [render_run(event, sources, channels, rng, {})]

    variants = []
    seen = set()
    for _ in range(RANDOM_RENDERS):
        audio, loop = render_run(event, sources, channels, rng, {})
        key = (len(audio), loop, float(np.abs(audio).sum()))
        if key not in seen:
            seen.add(key)
            variants.append((audio, loop))
    return variants


# --- Output ----------------------------------------------------------------


def encode_mp3(audio, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(RATE), "-ac", str(audio.shape[1]), "-i", "-",
         "-c:a", "libmp3lame", "-q:a", MP3_QUALITY, str(path)],
        input=np.ascontiguousarray(audio, dtype=np.float32).tobytes(),
        check=True,
    )


def file_name(path, index, count):
    stem = path.removeprefix("event:/")
    return f"{stem}.mp3" if count == 1 else f"{stem}-{index + 1}.mp3"


def seconds(value):
    return round(value, 6)


def convert(fmod_dir, out_dir):
    project = Project(fmod_dir / "Metadata")
    sources = Sources()
    assets = fmod_dir / "Assets"
    written = set()
    entries = []

    for ids in project.event_files:
        if not any(project.get(i).get("class") == "Event" for i in ids):
            continue
        event = Event(project, ids, assets)
        variants = render_event(event, sources)

        # Mixing can push past full scale: scale the samples down to
        # PEAK and give the difference back through the gain.
        peak = max(float(np.abs(audio).max(initial=0.0)) for audio, _ in variants)
        headroom_db = 20.0 * np.log10(peak / PEAK) if peak > PEAK else 0.0
        scale = db_to_gain(-headroom_db)

        out_variants = []
        for index, (audio, loop) in enumerate(variants):
            name = file_name(event.path, index, len(variants))
            encode_mp3(audio * scale, out_dir / name)
            written.add(name)
            out_variants.append(
                OrderedDict(
                    [
                        ("file", name),
                        ("channels", audio.shape[1]),
                        ("samples", len(audio)),
                        ("duration", seconds(len(audio) / RATE)),
                        ("loop", OrderedDict([("start", seconds(loop[0])), ("end", seconds(loop[1]))]) if loop else None),
                    ]
                )
            )

        entries.append(
            OrderedDict(
                [
                    ("path", event.path),
                    ("group", event.group),
                    ("positional", event.positional),
                    ("gain", round(event.gain_db + headroom_db, 2)),
                    ("variants", out_variants),
                ]
            )
        )
        print(f"{event.path}: {len(variants)} variant(s)")

    # Drop MP3s left over from an earlier run.
    for path in out_dir.rglob("*.mp3"):
        if path.relative_to(out_dir).as_posix() not in written:
            path.unlink()

    entries.sort(key=lambda e: e["path"])
    table = OrderedDict([("sampleRate", RATE), ("events", entries)])
    (out_dir / "Sounds.json").write_text(json.dumps(table, indent=2) + "\n")
    print(f"wrote {len(entries)} events, {len(written)} files to {out_dir}")


def main():
    if len(sys.argv) != 3:
        print("Usage: python3 scripts/convert_sounds.py path/to/FMODSound OutputFolder", file=sys.stderr)
        sys.exit(1)
    fmod_dir = pathlib.Path(sys.argv[1]).expanduser()
    out_dir = pathlib.Path(sys.argv[2])
    if not (fmod_dir / "Metadata").is_dir():
        print(f"error: {fmod_dir}/Metadata not found", file=sys.stderr)
        sys.exit(1)
    out_dir.mkdir(parents=True, exist_ok=True)
    convert(fmod_dir, out_dir)


if __name__ == "__main__":
    main()
