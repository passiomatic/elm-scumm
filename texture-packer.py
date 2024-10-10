#!/usr/bin/env python3
# -*- coding: utf-8 -*-
import json
from optparse import OptionParser

USAGE = """Convert TexturePacker 'Generic JSON Array' atlas into Elm code.

%prog input.json

"""

BOILERPLATE = """
{-| Sprites for game entities.
-}

"""


def generate(data):
    groups = {}
    for frame in data["frames"]:
        pieces = frame["filename"].split("/", 3)
        if len(pieces) == 3:
            # group/status/frame
            group, status, _ = pieces[0], pieces[1].title(), pieces[2]
        else:
            # group/frame
            group, status, _ = pieces[0], "", pieces[1]

        try:
            groups[group + status].append(frame)
        except KeyError:
            # First entry
            groups[group + status] = [frame]

    print(BOILERPLATE)
    print(f"entitiesSpriteSheetUrl =\n\t'{data['meta']['image']}'\n")
    for key, group in groups.items():
        print(generate_anim(key, group))


def generate_anim(group, frames):

    out = "%s = {\n" % group
    first, rest = frames[0], frames[1:]
    out += "  ("
    out += generate_frame(first['frame'])

    out += "   , ["
    for index, frame in enumerate(rest):
        if index > 0:
            out += "    , "
        out += generate_frame(frame['frame'])

    out += "    ] )\n  }\n"
    return out


def generate_frame(frame):
    x, y, w, h = frame["x"], frame["y"], frame["w"], frame["h"]
    return "sprite entities { xmin = %d, xmax = %d, ymin = %d, ymax = %d }\n" % (x, x + w - 1, y, y + h - 1)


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
