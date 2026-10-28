"""Walks a game's asset folder (e.g. ./Delores, or a sibling folder of the
same shape, e.g. ./ManiacMansion) and generates src/Manifest.elm: a flat,
literal list of every real game asset, bucketed by kind, so the running
game can load everything upfront (see design/ discussion on
manifest-driven loading) instead of discovering files while Zak scripts
run. Not married to one game -- another game just needs its own folder
of the same shape and a re-run of this script pointed at it (`make
manifest GAME=ManiacMansion`). No default folder on purpose -- which game is
being built should always be explicit at the call site, never assumed.

Bucketing is by exact subfolder + extension, not extension alone --
Scenes/*.json (scene geometry) and SpriteSheets/*.json (sprite frame
data) must never collide into one bucket just because both are .json.

The repo's Shared/ folder (the Zak helpers every game uses as they are)
is walked too: its .zak files join `sources`, keyed `Shared/<file>`, the
way a game's Boot.zak includes them (`include("Shared/VerbHelpers.zak")`).
Anything else in Shared/ prints a warning: no other asset kind is shared
yet.

Each entry is a (key, path) pair: `path` is relative to the site root
(`Delores/Scenes/Diner.json`, `Shared/VerbHelpers.zak`), the real fetch
URL; `key` is what Main.elm/Engine.Boot
already look this asset up by elsewhere in the running game (a Zak
`include("Scenes/Diner.zak")` call, a scene's own `sheet` field, an
actor's `default_costume`, ...) -- for `sources`, `key` equals `path`
verbatim (the file's own path relative to the game folder, e.g.
`"Scenes/Diner.zak"`), matching what a real `include(...)` call passes;
every other category keys by bare filename without extension (matches
SceneId/sheet name/costume name/yack name, all of which are
extension-less already).

.dinky/.wimpy (legacy SCUMM source, never fetched by the running game),
.DS_Store and __pycache__ are skipped. Anything else under the game
folder that doesn't match one of the seven known patterns prints a
warning instead of disappearing silently -- likely a new asset kind this
script doesn't know about yet, not something to just drop.

Usage: python3 scripts/manifest.py GameFolder
       (GameFolder is relative to the repo root, e.g. "Delores")
"""

import pathlib
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
SHARED_FOLDER = "Shared"
OUT_PATH = REPO_ROOT / "src" / "Manifest.elm"

SKIPPED_NAMES = {".DS_Store"}
SKIPPED_DIR_NAMES = {"__pycache__"}
SKIPPED_SUFFIXES = {".dinky", ".wimpy"}

# Sounds/*.mp3 (written by scripts/convert_sounds.py) aren't listed: the
# event table, Sounds/Sounds.json, indexes them itself, and the game loads
# them from it, small ones at boot and big ones on first play
# (design/Sounds.md, "Loading").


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

    if parts == ("Sounds", "Sounds.json"):
        return "soundTable", stem

    # Read by Engine.Yack.Compiler, not Zak, so they're not sources: a Zak
    # `include` of one would fail.
    if len(parts) == 2 and parts[0] == "Yacks" and suffix == ".yack":
        return "yacks", stem

    return None


def collect(game_dir):
    buckets = {"sources": [], "scenes": [], "spriteSheetData": [], "textures": [], "costumes": [], "soundTable": [], "yacks": []}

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
        if rel_path.parts[0] == "Sounds" and rel_path.suffix == ".mp3":
            continue
        result = bucket_for(rel_path)
        if result is None:
            print(f"warning: unrecognized asset, skipped: {game_dir.name}/{rel_path}", file=sys.stderr)
            continue

        list_name, key = result
        buckets[list_name].append((key, f"{game_dir.name}/{rel_path.as_posix()}"))

    return buckets


def collect_shared(shared_dir):
    """The shared Zak sources, as (key, path) pairs: both `Shared/<file>`,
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


def elm_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def elm_pair_list(pairs):
    if not pairs:
        return "[]"
    lines = [f"    ( {elm_string(key)}, {elm_string(path)} )" for key, path in pairs]
    return "[ " + "\n    , ".join(line.strip() for line in lines) + "\n    ]"


def render(buckets, game_folder):
    total = sum(len(v) for v in buckets.values())

    return f"""-- GENERATED by scripts/manifest.py -- do not edit by hand.
-- Run `make manifest GAME={game_folder}` after
-- adding/removing/renaming a file under {game_folder}/ or Shared/.


module Manifest exposing (baseFolder, costumes, scenes, soundTable, sources, spriteSheetData, textures, totalFiles, yacks)

{{-| Every real game asset under `{game_folder}/`, and the Zak helpers
under `Shared/`, as `( key, path )` pairs -- `path` relative to the site
root, the real fetch URL; `key` is what the rest of the game already
looks this asset up by (a Zak `include(...)` call, a scene's own `sheet`
field, an actor's `default_costume`, ...). Loaded upfront, in full,
before any Zak script runs -- see `Main.elm`'s `LoadingModel`.

`baseFolder` is the game's own folder, for the tools that load a game
asset by its name (`Tools.SceneStudio`, `Tools.AnimationStudio`).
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


soundTable : List ( String, String )
soundTable =
    {elm_pair_list(buckets["soundTable"])}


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

    buckets = collect(game_dir)
    buckets["sources"] = sorted(collect_shared(REPO_ROOT / SHARED_FOLDER) + buckets["sources"])
    OUT_PATH.write_text(render(buckets, game_folder))
    total = sum(len(v) for v in buckets.values())
    print(f"wrote {OUT_PATH} ({total} files, from {game_folder}/ and {SHARED_FOLDER}/)")


if __name__ == "__main__":
    main()
