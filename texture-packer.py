#!/usr/bin/env python3
import json
from optparse import OptionParser

USAGE = """Convert TexturePacker 'Generic JSON Array' atlas into Elm code.

%prog input.json

"""

BOILERPLATE = """
module Frames.Hero exposing (..)

{-| Sprites for '%s' actor.
-}

import Sprites exposing (Sprite)

"""


def generate(data):
    groups = {}
    for frame in data["frames"]:
        pieces = frame["filename"].split("/", 3)
        if len(pieces) == 3:
            # group/status/frame
            group, status, _ = pieces[0].lower(), pieces[1], pieces[2]
        else:
            # group/frame
            group, status, _ = pieces[0].lower(), "", pieces[1]

        try:
            groups[group + status].append(frame)
        except KeyError:
            # First entry
            groups[group + status] = [frame]

    print(BOILERPLATE % group.title())
    print(f"atlasUrl =\n\t\"{data['meta']['image']}\"\n")
    for key, group in groups.items():
        print(generate_anim(key, group))


def generate_anim(group, frames):

    out = f"{group}Frames: ( Sprite, List Sprite )\n"
    out += "%sFrames = \n" % group
    first, rest = frames[0], frames[1:]
    out += "  ("
    out += generate_frame(first['frame'])

    out += "   , ["
    for index, frame in enumerate(rest):
        if index > 0:
            out += "    , "
        out += generate_frame(frame['frame'])

    out += "    ] )\n"
    return out


def generate_frame(frame):
    x, y, w, h = frame["x"], frame["y"], frame["w"], frame["h"]
    return "{ x = %d, width = %d, y = %d, height = %d }\n" % (x, w - 1, y, h - 1)


def main():
    parser = OptionParser(usage=USAGE)

    _, args = parser.parse_args()
    if len(args) < 1:
        parser.error('not enough arguments given')

    with open(args[0]) as f:
        data = json.load(f)        
        generate(data)


if __name__ == "__main__":
    main()
