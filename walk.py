#!/usr/bin/env python3
import os
import json
from pathlib import Path
from jinja2 import Environment, FileSystemLoader
import tiled

env = Environment(loader=FileSystemLoader(searchpath=os.getcwd()))
template = env.get_template('./templates/walk.jinja')

CODEGEN_MARKER = ("!CODEGEN", "walk")

GAME_DIR = Path('./game')
OUTPUT_DIR = Path('./src')
SRC_DIR = Path('./src/Rooms')

WALK_AREA_OBJECT = "walk"
WALK_HOLE_OBJECT = "hole"

ROOMS = [
    "TestRoom",
    "TestRoom2",
    "BaseCorridor1",
]

def main():
    walk_areas = {}

    for room in ROOMS:
        try:
            room_objects, w, h = parse_tiled_objects(
                GAME_DIR.joinpath(f"{room}.tmj"))
        except IOError:
            print(f"WARNING: could not find Tiled file for {room} room, skipped")
            continue

        try:
            walk_area = room_objects[WALK_AREA_OBJECT]
        except KeyError:
            print(f"WARNING: could not find {WALK_AREA_OBJECT} object for {room} room, skipped")
            continue

        # print(walk_area)
        walk_hole = None
        try:
            walk_hole = room_objects[WALK_HOLE_OBJECT]
        except KeyError:
            pass

        walk_areas[room] = (walk_area, walk_hole)

    source = template.render(walk_areas=walk_areas)
    output_path = OUTPUT_DIR.joinpath('WalkAreas.elm')
    with open(output_path, 'w', encoding='utf-8') as f:
        f.write(source)
        print(f"Written {len(walk_areas)} room walk area(s) into {output_path} file.")

# def replace_marker(filename, source):
#     marker, symbol = CODEGEN_MARKER
#     output_path = SRC_DIR.joinpath(filename)
#     with open(output_path, 'r+', encoding='utf-8') as f:
#         data = f.read()
#         data = data.replace(f"-- {marker} {symbol}", f"-- {marker} {symbol}" + f"\n\n{symbol}=" + source)
#         f.seek(0)
#         f.write(data)
#         f.truncate()

def parse_tiled_objects(filename):
    objects = []
    w = h = 0
    with open(filename) as infile:
        data = json.load(infile)
        objects = tiled.get_object_layers(data)
        w = data['tilewidth'] * data['width']
        h = data['tileheight'] * data['height']
    return objects, w, h


if __name__ == "__main__":
    # TODO: Add glob patters here to load up rooms files from CLI
    main()
