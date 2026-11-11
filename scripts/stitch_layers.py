"""Joins the layers DeloresDev splits into pieces back into one picture,
in a scene's sprite sheet, so that every background and layer is one
frame (`Engine.Scene.LayerEntry.name`).

DeloresDev splits a layer wider than its sheets allow, about 2048 px,
into frames it places side by side: AStreet's and MainStreet's
background, hills and foreground are each a `<name>_left` and a
`<name>_right`. This pastes each list of pieces into one frame, named as
`convert_wimpy.layer_name` names it (`hills`): each piece at the sum of
the earlier pieces' `sourceSize` widths, at its own trim offset, the
transparent edges then trimmed off again. The pieces' frames are
dropped, and the sheet is packed again, in rows, with TexturePacker's
3 px border and 4 px between frames. Every other frame keeps its name,
its trim and its place in the JSON; only its place in the PNG changes.

Run it on DeloresDev's own sheet, which still has the pieces: after
copying `SpriteSheets/<Scene>.{json,png}` from DeloresDev again, run it
for that scene. The scene's .wimpy lists the pieces.

Usage: .venv/bin/python scripts/stitch_layers.py ../DeloresDev/Wimpy/AStreet.wimpy delores/SpriteSheets/AStreet.json
       (Pillow, from requirements.txt)
"""

import json
import sys
from pathlib import Path

from PIL import Image

from convert_wimpy import layer_name
from wimpy_parser import parse_wimpy

BORDER = 3
PADDING = 4
# WebGL 1 guarantees less, but nearly every device takes 4096 px.
MAX_SIZE = 4096


def split_layers(source):
    """The background's and layers' name lists that have several pieces."""
    names = [source["background"]] + [layer["name"] for layer in source.get("layers", [])]
    return [n for n in names if isinstance(n, list) and len(n) > 1]


def crop(atlas, entry):
    f = entry["frame"]
    return atlas.crop((f["x"], f["y"], f["x"] + f["w"], f["y"] + f["h"]))


def joined(atlas, frames, pieces):
    """The pieces pasted side by side, as (image, entry) with the entry's
    `frame` still to place."""
    for piece in pieces:
        if piece not in frames:
            raise SystemExit(f"error: {piece} isn't in the sheet: run this on DeloresDev's own sheet")
        if frames[piece]["rotated"]:
            raise SystemExit(f"error: {piece} is rotated in the sheet, which this doesn't handle")
    width = sum(frames[p]["sourceSize"]["w"] for p in pieces)
    height = max(frames[p]["sourceSize"]["h"] for p in pieces)
    canvas = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    x = 0
    for piece in pieces:
        entry = frames[piece]
        canvas.paste(crop(atlas, entry), (x + entry["spriteSourceSize"]["x"], entry["spriteSourceSize"]["y"]))
        x += entry["sourceSize"]["w"]
    left, top, right, bottom = canvas.getbbox(alpha_only=True)
    entry = {
        "frame": None,
        "rotated": False,
        "trimmed": (left, top, right, bottom) != (0, 0, width, height),
        "spriteSourceSize": {"x": left, "y": top, "w": right - left, "h": bottom - top},
        "sourceSize": {"w": width, "h": height},
    }
    return canvas.crop((left, top, right, bottom)), entry


def pack(images, min_width):
    """Places every image in rows, tallest first: name -> (x, y), and the
    sheet's size."""
    width = max(min_width, max(image.width for image in images.values()) + 2 * BORDER)
    order = sorted(images, key=lambda name: (-images[name].height, -images[name].width, name))
    places = {}
    x, y, row_height = BORDER, BORDER, 0
    for name in order:
        image = images[name]
        if x + image.width + BORDER > width:
            x, y, row_height = BORDER, y + row_height + PADDING, 0
        places[name] = (x, y)
        x += image.width + PADDING
        row_height = max(row_height, image.height)
    return places, (width, y + row_height + BORDER)


def rect(values, keys):
    return "{" + ",".join(f'"{k}":{values[k]}' for k in keys) + "}"


def sheet_json(frames, meta):
    """TexturePacker's own layout of its JSON hash format."""
    entries = [
        f'"{name}":\n{{\n'
        f'\t"frame": {rect(e["frame"], "xywh")},\n'
        f'\t"rotated": {json.dumps(e["rotated"])},\n'
        f'\t"trimmed": {json.dumps(e["trimmed"])},\n'
        f'\t"spriteSourceSize": {rect(e["spriteSourceSize"], "xywh")},\n'
        f'\t"sourceSize": {rect(e["sourceSize"], "wh")}\n'
        "}"
        for name, e in frames.items()
    ]
    meta_lines = [f'\t"{k}": {rect(v, "wh") if k == "size" else json.dumps(v)}' for k, v in meta.items()]
    return '{"frames": {\n\n' + ",\n".join(entries) + "},\n" + '"meta": {\n' + ",\n".join(meta_lines) + "\n}\n}\n"


def main():
    if len(sys.argv) != 3:
        print(__doc__.split("Usage: ")[1], file=sys.stderr)
        sys.exit(1)
    wimpy_path, sheet_path = Path(sys.argv[1]), Path(sys.argv[2])
    source = parse_wimpy(wimpy_path.read_text())
    sheet = json.loads(sheet_path.read_text())
    png_path = sheet_path.with_name(sheet["meta"]["image"])
    atlas = Image.open(png_path).convert("RGBA")
    frames = sheet["frames"]

    splits = split_layers(source)
    if not splits:
        raise SystemExit(f"error: {wimpy_path.name} has no layer split into pieces")

    # The joined frames take their first piece's place in the JSON.
    joined_frames = {}
    for pieces in splits:
        joined_frames[pieces[0]] = (layer_name(pieces), *joined(atlas, frames, pieces))
    dropped = {piece for pieces in splits for piece in pieces}

    entries, images = {}, {}
    for name, entry in frames.items():
        if name in joined_frames:
            new_name, image, new_entry = joined_frames[name]
            if new_name in frames:
                raise SystemExit(f"error: the sheet already has a frame named {new_name}")
            entries[new_name], images[new_name] = new_entry, image
        elif name not in dropped:
            entries[name], images[name] = dict(entry), crop(atlas, entry)

    places, (width, height) = pack(images, sheet["meta"]["size"]["w"])
    if width > MAX_SIZE or height > MAX_SIZE:
        raise SystemExit(f"error: the sheet would be {width} x {height} px, over {MAX_SIZE}")
    out = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    for name, (x, y) in places.items():
        out.paste(images[name], (x, y))
        entries[name]["frame"] = {"x": x, "y": y, "w": images[name].width, "h": images[name].height}

    meta = {k: v for k, v in sheet["meta"].items() if k != "smartupdate"}
    meta["size"] = {"w": width, "h": height}
    out.save(png_path, optimize=True)
    sheet_path.write_text(sheet_json(entries, meta))
    print(f"wrote {sheet_path} and {png_path.name}: {width} x {height} px, {len(splits)} layers joined")


if __name__ == "__main__":
    main()
