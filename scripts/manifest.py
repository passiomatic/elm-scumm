"""Walks a game's asset folder (e.g. ./Delores, or a sibling folder of the
same shape, e.g. ./maniac) and generates src/Manifest.elm: a flat,
literal list of every real game asset, bucketed by kind, so the running
game can load everything upfront (see design/ discussion on
manifest-driven loading) instead of discovering files while Zak scripts
run. Not married to one game -- another game just needs its own folder
of the same shape and a re-run of this script pointed at it (`make
manifest GAME=maniac`). No default folder on purpose -- which game is
being built should always be explicit at the call site, never assumed.

Bucketing is by exact subfolder + extension, not extension alone --
Scenes/*.json (scene geometry) and SpriteSheets/*.json (sprite frame
data) must never collide into one bucket just because both are .json.

The repo's shared/ folder (the Zak helpers every game uses as they are)
is walked too: its .zak files join `sources`, keyed `shared/<file>`, the
way a game's Boot.zak includes them (`include("shared/VerbHelpers.zak")`).
Anything else in shared/ prints a warning: no other asset kind is shared
yet.

Each entry is a (key, path) pair: `path` is relative to the site root
(`delores/Scenes/Diner.json`, `shared/VerbHelpers.zak`), the real fetch
URL; `key` is what Main.elm/Engine.Boot
already look this asset up by elsewhere in the running game (a Zak
`include("Scenes/Diner.zak")` call, a scene's own `sheet` field, an
actor's `default_costume`, ...) -- for `sources`, `key` equals `path`
verbatim (the file's own path relative to the game folder, e.g.
`"Scenes/Diner.zak"`), matching what a real `include(...)` call passes;
every other category keys by bare filename without extension (matches
SceneId/sheet name/costume name/yack name, all of which are
extension-less already).

.dinky (DeloresDev source still to port, never fetched by the running game),
.DS_Store and __pycache__ are skipped. Anything else under the game
folder that doesn't match one of the seven known patterns prints a
warning instead of disappearing silently -- likely a new asset kind this
script doesn't know about yet, not something to just drop.

The game's Settings.toml (at the root of its folder) is not an asset: it
becomes src/Settings.elm, one Elm constant per setting
(`Settings.screenWidth` for `[screen] width`), next to src/Manifest.elm.
Both are written by the same run, so a build never mixes one game's assets
with another game's settings. Every game sets every setting in `SETTINGS`;
a missing, unknown or mistyped one stops the run, and nothing is written.

The game's sounds, Sounds/*.mp3, are listed with their lengths in seconds,
read from Sounds/Sounds.json (written by the converter that made the
MP3s, `scripts/convert_sounds.py` for Delores), as `Manifest.sounds`:
keyed by their path under Sounds/, what a Zak `Sound.define(...)` names.
They aren't fetched upfront with the rest (design/Sounds.md, "Loading").
An MP3 the list leaves out, or a listed one that's missing, prints a
warning.

The game's fonts live in Fonts/: a Fonts/fonts.css with their @font-face
rules, and the font files it names. When fonts.css is there, its path is
`Manifest.fontStylesheet`, which the game links into the page; the rest
of Fonts/ is fetched by the browser through it, so it isn't listed.

Usage: python3 scripts/manifest.py GameFolder
       (GameFolder is relative to the repo root, e.g. "delores")
"""

import json
import pathlib
import re
import sys
import tomllib

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
SHARED_FOLDER = "shared"
OUT_PATH = REPO_ROOT / "src" / "Manifest.elm"
SETTINGS_FILE = "Settings.toml"
SETTINGS_OUT_PATH = REPO_ROOT / "src" / "Settings.elm"
FONTS_FOLDER = "Fonts"
FONT_STYLESHEET = "fonts.css"

SKIPPED_NAMES = {".DS_Store"}
SKIPPED_DIR_NAMES = {"__pycache__"}
SKIPPED_SUFFIXES = {".dinky"}

# Every setting a game's Settings.toml sets: its table, its key, its Elm
# type and its doc comment in src/Settings.elm.
SETTINGS = [
    (
        "build",
        "debug",
        "Bool",
        "Whether this is a debug build: the `d` key shows the debug overlay\n(`Engine.Ui.DebugOverlay`) and the inspector (`Engine.Ui.Inspector`).",
    ),
    (
        "screen",
        "width",
        "Float",
        "The screen's width in real pixels: the WebGL canvas is always this\nsize, whatever the browser window's.",
    ),
    (
        "screen",
        "height",
        "Float",
        "The screen's height in real pixels (`screenWidth`). Every scene is\nauthored so that its full height fits: `size.y * pixelScale` is this.",
    ),
    (
        "ui",
        "sheet",
        "String",
        "The sprite sheet the on-screen buttons are drawn from\n(`Engine.Ui.Button`), one of the game's `SpriteSheets/`.",
    ),
    (
        "ui",
        "back_button_frame",
        "String",
        "The close-ups' back button's frame in `uiSheet`.",
    ),
    (
        "ui",
        "back_button_color",
        "Color",
        "The back button's tint, a `#rrggbb` color its art is multiplied by.",
    ),
    (
        "ui",
        "back_button_hover_color",
        "Color",
        "The back button's tint while the mouse is over it.",
    ),
    (
        "ui",
        "options_button_frame",
        "String",
        "The options button's frame in `uiSheet`.",
    ),
]

# The `[ui]` keys that name a frame of its `sheet`.
UI_FRAMES = ["back_button_frame", "options_button_frame"]

# The Elm type each kind of setting becomes: a color is a `#rrggbb`
# string, checked here.
ELM_TYPES = {"Bool": "Bool", "Float": "Float", "String": "String", "Color": "String"}

SOUNDS_FOLDER = "Sounds"
SOUND_LENGTHS_FILE = "Sounds.json"


def bucket_for(path):
    """`path` is relative to the game folder. Returns (list_name, key) or
    None if this file isn't a known asset kind at all (SKIPPED_* filters
    run before this, so None here means "unrecognized", not "skipped")."""
    parts = path.parts
    suffix = path.suffix
    stem = path.stem

    if suffix == ".zak":
        return "sources", path.as_posix()

    if len(parts) == 2 and parts[0] == "Scenes" and suffix == ".json":
        return "scenes", stem

    if len(parts) == 2 and parts[0] == "SpriteSheets" and suffix == ".json":
        return "spriteSheetData", stem

    if len(parts) == 2 and parts[0] == "SpriteSheets" and suffix == ".png":
        return "textures", stem

    if len(parts) == 2 and parts[0] == "Costumes" and suffix == ".json":
        return "costumes", stem

    # Read by Engine.Yack.Compiler, not Zak, so they're not sources: a Zak
    # `include` of one would fail.
    if len(parts) == 2 and parts[0] == "Yacks" and suffix == ".yack":
        return "yacks", stem

    return None


def collect(game_dir):
    buckets = {"sources": [], "scenes": [], "spriteSheetData": [], "textures": [], "costumes": [], "yacks": []}

    for path in sorted(game_dir.rglob("*")):
        if path.is_dir():
            continue
        if any(part in SKIPPED_DIR_NAMES for part in path.parts):
            continue
        if path.name in SKIPPED_NAMES:
            continue
        if path.suffix in SKIPPED_SUFFIXES:
            continue

        rel_path = path.relative_to(game_dir)
        # Listed by `read_sounds`, not fetched upfront.
        if rel_path.parts[0] == SOUNDS_FOLDER:
            continue
        # Fetched by the browser, through `font_stylesheet`'s link.
        if rel_path.parts[0] == FONTS_FOLDER:
            continue
        # Compiled into src/Settings.elm (`read_settings`), not fetched.
        if rel_path.as_posix() == SETTINGS_FILE:
            continue
        result = bucket_for(rel_path)
        if result is None:
            print(f"warning: unrecognized asset, skipped: {game_dir.name}/{rel_path}", file=sys.stderr)
            continue

        list_name, key = result
        buckets[list_name].append((key, f"{game_dir.name}/{rel_path.as_posix()}"))

    return buckets


def collect_shared(shared_dir):
    """The shared Zak sources, as (key, path) pairs: both `shared/<file>`,
    the include key and the URL alike."""
    sources = []
    if not shared_dir.is_dir():
        return sources

    for path in sorted(shared_dir.rglob("*")):
        if path.is_dir() or path.name in SKIPPED_NAMES:
            continue
        if any(part in SKIPPED_DIR_NAMES for part in path.parts):
            continue

        rel_path = f"{SHARED_FOLDER}/{path.relative_to(shared_dir).as_posix()}"
        if path.suffix != ".zak":
            print(f"warning: only .zak files are shared, skipped: {rel_path}", file=sys.stderr)
            continue

        sources.append((rel_path, rel_path))

    return sources


def read_sounds(game_dir):
    """Every Sounds/*.mp3 with its length in seconds, from Sounds.json,
    sorted by path; none for a game without Sounds.json."""
    sounds_dir = game_dir / SOUNDS_FOLDER
    lengths_path = sounds_dir / SOUND_LENGTHS_FILE
    if not lengths_path.is_file():
        return []
    lengths = json.loads(lengths_path.read_text())
    on_disk = {path.relative_to(sounds_dir).as_posix() for path in sounds_dir.rglob("*.mp3")}
    for name in sorted(on_disk - lengths.keys()):
        print(f"warning: not in {SOUND_LENGTHS_FILE}, can't be played: {game_dir.name}/{SOUNDS_FOLDER}/{name}", file=sys.stderr)
    for name in sorted(lengths.keys() - on_disk):
        print(f"warning: in {SOUND_LENGTHS_FILE} but missing: {game_dir.name}/{SOUNDS_FOLDER}/{name}", file=sys.stderr)
    return sorted((name, float(seconds)) for name, seconds in lengths.items() if name in on_disk)


def read_settings(game_dir):
    """The game's Settings.toml, checked against `SETTINGS`, as
    (Elm name, Elm type, Elm value, doc) tuples. Exits with every problem
    found, naming the file and the setting."""
    path = game_dir / SETTINGS_FILE
    shown = f"{game_dir.name}/{SETTINGS_FILE}"
    if not path.is_file():
        print(f"error: {shown} not found: every game sets its settings there", file=sys.stderr)
        sys.exit(1)

    try:
        values = tomllib.loads(path.read_text())
    except tomllib.TOMLDecodeError as error:
        print(f"error: {shown}: {error}", file=sys.stderr)
        sys.exit(1)

    problems = []
    settings = []
    known = set()
    for table, key, elm_type, doc in SETTINGS:
        known.add((table, key))
        entries = values.get(table)
        value = entries.get(key) if isinstance(entries, dict) else None
        if value is None:
            problems.append(f"{table}.{key} is missing")
            continue
        # A bool is a Python int too.
        if elm_type == "Float" and (isinstance(value, bool) or not isinstance(value, (int, float))):
            problems.append(f"{table}.{key} must be a number, not {value!r}")
            continue
        if elm_type == "Bool" and not isinstance(value, bool):
            problems.append(f"{table}.{key} must be true or false, not {value!r}")
            continue
        if elm_type in ("String", "Color") and not isinstance(value, str):
            problems.append(f"{table}.{key} must be a string, not {value!r}")
            continue
        if elm_type == "Color" and not re.fullmatch(r"#[0-9a-fA-F]{6}", value):
            problems.append(f"{table}.{key} must be a #rrggbb color, not {value!r}")
            continue
        elm_value = elm_string(value) if isinstance(value, str) else repr(value)
        settings.append((camel_case(table, key), ELM_TYPES[elm_type], elm_value, doc))

    for table, entries in values.items():
        if not isinstance(entries, dict):
            problems.append(f"{table} is not a known setting: settings go in tables, like [screen]")
            continue
        for key in entries:
            if (table, key) not in known:
                problems.append(f"{table}.{key} is not a known setting")

    if not problems:
        problems += check_ui(game_dir, values["ui"])

    if problems:
        for problem in problems:
            print(f"error: {shown}: {problem}", file=sys.stderr)
        sys.exit(1)

    return settings


def check_ui(game_dir, ui):
    """The problems with the buttons' art in `[ui]`: its `sheet` must be
    one of the game's sprite sheets, with each of `UI_FRAMES` in it."""
    sheet = ui["sheet"]
    data = game_dir / "SpriteSheets" / f"{sheet}.json"
    if not data.is_file() or not data.with_suffix(".png").is_file():
        return [f"ui.sheet: no sprite sheet {sheet!r} in {game_dir.name}/SpriteSheets/"]
    frames = json.loads(data.read_text()).get("frames", {})
    return [
        f"ui.{key}: no frame {ui[key]!r} in {game_dir.name}/SpriteSheets/{sheet}.json"
        for key in UI_FRAMES
        if ui[key] not in frames
    ]


def camel_case(table, key):
    """`screen`, `width` -> `screenWidth`; `ui`, `back_button_frame` ->
    `uiBackButtonFrame`."""
    words = table.split("_") + key.split("_")
    return words[0] + "".join(word.capitalize() for word in words[1:])


def render_settings(settings, game_folder):
    names = ", ".join(sorted(name for name, _, _, _ in settings))
    definitions = "\n\n\n".join(
        f"""{{-| {doc}
-}}
{name} : {elm_type}
{name} =
    {value}"""
        for name, elm_type, value, doc in settings
    )

    return f"""-- GENERATED by scripts/manifest.py from {game_folder}/{SETTINGS_FILE} -- do not edit by hand.
-- Run `make manifest GAME={game_folder}` after changing it.


module Settings exposing ({names})

{{-| The settings of the game in `{game_folder}/`: the values the engine
reads that each game sets for itself, in its `{SETTINGS_FILE}`.
-}}


{definitions}
"""


def elm_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def elm_pair_list(pairs):
    if not pairs:
        return "[]"
    lines = [f"    ( {elm_string(key)}, {elm_string(path)} )" for key, path in pairs]
    return "[ " + "\n    , ".join(line.strip() for line in lines) + "\n    ]"


def elm_sound_list(sounds):
    if not sounds:
        return "[]"
    lines = [f"( {elm_string(name)}, {seconds!r} )" for name, seconds in sounds]
    return "[ " + "\n    , ".join(lines) + "\n    ]"


def font_stylesheet(game_dir):
    """The path of the game's Fonts/fonts.css, relative to the site root,
    or None when it has none."""
    if (game_dir / FONTS_FOLDER / FONT_STYLESHEET).is_file():
        return f"{game_dir.name}/{FONTS_FOLDER}/{FONT_STYLESHEET}"
    return None


def elm_maybe_string(value):
    return "Nothing" if value is None else f"Just {elm_string(value)}"


def render(buckets, sounds, fonts, game_folder):
    total = sum(len(v) for v in buckets.values())

    return f"""-- GENERATED by scripts/manifest.py -- do not edit by hand.
-- Run `make manifest GAME={game_folder}` after
-- adding/removing/renaming a file under {game_folder}/ or shared/.


module Manifest exposing (baseFolder, costumes, fontStylesheet, scenes, sounds, sources, spriteSheetData, textures, totalFiles, yacks)

{{-| Every real game asset under `{game_folder}/`, and the Zak helpers
under `shared/`, as `( key, path )` pairs -- `path` relative to the site
root, the real fetch URL; `key` is what the rest of the game already
looks this asset up by (a Zak `include(...)` call, a scene's own `sheet`
field, a costume `Actor.set_costume` names, ...). Loaded upfront, in full,
before any Zak script runs -- see `Main.elm`'s `LoadingModel`.

`baseFolder` is the game's own folder, for the tools that load a game
asset by its name (`Tools.SceneStudio`, `Tools.AnimationStudio`).

`sounds` are the game's MP3s, by their path under `Sounds/`, with their
lengths in seconds: not loaded upfront, but by `Engine.Sound`'s rules.
`totalFiles` doesn't count them.

`fontStylesheet` is the game's `Fonts/fonts.css`, if it has one: the
page links it, and the browser fetches the fonts it names. The loading
screen doesn't wait for it, and `totalFiles` doesn't count it.
-}}


baseFolder : String
baseFolder =
    {elm_string(game_folder)}


sources : List ( String, String )
sources =
    {elm_pair_list(buckets["sources"])}


scenes : List ( String, String )
scenes =
    {elm_pair_list(buckets["scenes"])}


spriteSheetData : List ( String, String )
spriteSheetData =
    {elm_pair_list(buckets["spriteSheetData"])}


textures : List ( String, String )
textures =
    {elm_pair_list(buckets["textures"])}


costumes : List ( String, String )
costumes =
    {elm_pair_list(buckets["costumes"])}


fontStylesheet : Maybe String
fontStylesheet =
    {elm_maybe_string(fonts)}


sounds : List ( String, Float )
sounds =
    {elm_sound_list(sounds)}


yacks : List ( String, String )
yacks =
    {elm_pair_list(buckets["yacks"])}


totalFiles : Int
totalFiles =
    {total}
"""


def main():
    if len(sys.argv) != 2:
        print("Usage: python3 scripts/manifest.py GameFolder", file=sys.stderr)
        sys.exit(1)

    game_folder = sys.argv[1]
    game_dir = REPO_ROOT / game_folder

    if not game_dir.is_dir():
        print(f"error: {game_dir} not found", file=sys.stderr)
        sys.exit(1)

    settings = read_settings(game_dir)
    buckets = collect(game_dir)
    buckets["sources"] = sorted(collect_shared(REPO_ROOT / SHARED_FOLDER) + buckets["sources"])
    sounds = read_sounds(game_dir)
    fonts = font_stylesheet(game_dir)
    OUT_PATH.write_text(render(buckets, sounds, fonts, game_folder))
    SETTINGS_OUT_PATH.write_text(render_settings(settings, game_folder))
    total = sum(len(v) for v in buckets.values())
    print(f"wrote {OUT_PATH} ({total} files and {len(sounds)} sounds, from {game_folder}/ and {SHARED_FOLDER}/)")
    print(f"wrote {SETTINGS_OUT_PATH} ({len(settings)} settings, from {game_folder}/{SETTINGS_FILE})")


if __name__ == "__main__":
    main()
