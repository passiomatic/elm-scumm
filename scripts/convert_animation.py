"""Converts a DeloresDev costume file (`Animation/<Name>Animation.json`,
which despite its extension is in the same unquoted `key: value` format
as a .wimpy file) into this repo's JSON costume format
(Engine.Animation.codec's own shape, see src/Engine/Animation.elm):

  - layer `offsets` from "{x,y}" strings to {"x": ..., "y": ...} objects,
    with y flipped into this codebase's top-down convention (`y = -y`,
    the same flip convert_wimpy.py applies to object offsets): DeloresDev's
    offsets point y up (`reach_low_front` moves its head by y = -13, down),
    room space points it down, so nothing needs to flip it again at
    runtime;
  - `triggers` entries `NULL` to JSON `null`, a layer's and a flat
    animation's own (`DeloresVomitAnimation`'s `vomit_right`).

Everything else is kept verbatim. Validated against the three costumes in
Delores/Costumes (Delores, Dave, Coroner): without the y flip it reproduces
them exactly.

Usage: python3 convert_animation.py path/to/NameAnimation.json path/to/NameAnimation.json
"""

import json
import sys
from collections import OrderedDict

from wimpy_parser import parse_wimpy


def convert_offset(s):
    """"{x,y}" -> {"x": x, "y": -y}, y flipped from floor-up to top-down."""
    x, y = [int(v) for v in s.strip("{}").split(",")]
    return OrderedDict([("x", x), ("y", -y)])


def convert_trigger(trigger):
    return None if trigger == "NULL" else trigger


def convert_layer(layer):
    out = OrderedDict(layer)
    if "offsets" in out:
        out["offsets"] = [convert_offset(o) for o in out["offsets"]]
    if "triggers" in out:
        out["triggers"] = [convert_trigger(t) for t in out["triggers"]]
    return out


def convert_animation(animation):
    out = OrderedDict(animation)
    if "triggers" in out:
        out["triggers"] = [convert_trigger(t) for t in out["triggers"]]
    if "layers" in out:
        out["layers"] = [convert_layer(layer) for layer in out["layers"]]
    return out


def convert(source):
    out = OrderedDict(source)
    out["animations"] = [convert_animation(a) for a in source["animations"]]
    return out


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(1)

    in_path, out_path = sys.argv[1], sys.argv[2]
    with open(in_path) as f:
        source = parse_wimpy(f.read())

    with open(out_path, "w") as f:
        f.write(json.dumps(convert(source), indent=2) + "\n")


if __name__ == "__main__":
    main()
