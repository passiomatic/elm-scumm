#!/usr/bin/env python3
import json
from optparse import OptionParser

USAGE = """Convert TexturePacker 'Generic JSON Array' atlas into Elm code.

%prog input.json

"""

BOILERPLATE = """module Artwork.%sFrames exposing (..)

{-| Animation frames for '%s' actor(s).
-}

import Sprite exposing (Frame)

"""

ICON_FILE = "icon.png"

def generate(data):
    groups = {}
    for frame in data["frames"]:
        pieces = frame["filename"].split("/", 3)
        if len(pieces) == 4:
            # group/item/status/frame
            group, item, status, filename = pieces[0].lower(), pieces[1], pieces[2], pieces[3] 
        else:
            # group/item/frame
            group, item, status, filename = pieces[0].lower(), pieces[1], "", pieces[2]

        if filename == ICON_FILE:
            filename = "Icon"
        else: 
            filename = ""

        try:
            groups[group + item + status + filename].append(frame)
        except KeyError:
            groups[group + item + status + filename] = [frame]

    print(BOILERPLATE % (group.title(), group.title()))
    # print(f"atlasUrl =\n  \"./art/{data['meta']['image']}\"\n")
    for key, group in groups.items():
        print(generate_anim(key, group))


def generate_anim(group, frames):
    out = ""
    if len(frames) == 1:
        out += f"{group}: Frame\n"
        out += "%s = \n" % group
        first = frames[0] 
        out += "  "
        out += generate_frame(first['frame'])
        out += "\n"
    else:
        out += f"{group}Frames: ( Frame, List Frame )\n"
        out += "%sFrames = \n" % group
        first, rest = frames[0], frames[1:]
        out += "  ("
        out += generate_frame(first['frame'])

        out += "   , ["
        for index, frame in enumerate(rest):
            if index > 0:
                out += "    , "
            out += generate_frame(frame['frame'])

        out += "    ] )\n\n"
    return out


def generate_frame(frame):
    x, y, w, h = frame["x"], frame["y"], frame["w"], frame["h"]
    return "{ x = %d, width = %d, y = %d, height = %d }\n" % (x, w, y, h)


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
