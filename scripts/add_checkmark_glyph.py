"""Adds DeloresDev's check mark to Savior1 as a `✓` glyph (U+2713).

DeloresDev draws the assignment sheet's `✓` with a sprite, not a glyph:
`fontAddImage(NOTE_FONT, "✓", UI_SHEET+":text_checkmark_big", ...)`
(`Boot.dinky:123`), a white 20x20 frame of GameSheet tinted with the
text's color, next to Savior1 at 48 px. This traces the frame's opaque
pixels into one outline, so the glyph keeps the sprite's blocks and takes
the text's color as the sprite did:

- one sprite pixel is 1/48 em, so the check is as tall as at 48 px, just
  under the capitals;
- its bottom sits on the baseline, as in a screenshot of the real game;
- it advances by its width plus one of Savior1's pixels (64 units), as
  the font's own letters do.

Usage: python3 add_checkmark_glyph.py DeloresDev/Fonts/Savior1.ttf
       delores/SpriteSheets/GameSheet.json misc/savior1.ttf

Needs fontTools and Pillow (requirements.txt).
"""

import json
import sys
from pathlib import Path

from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from PIL import Image

FRAME = "text_checkmark_big"
GLYPH = "checkmark"
CODEPOINT = 0x2713
FONT_SIZE = 48
FONT_PIXEL = 64


def opaque_pixels(sheet_json):
    """The frame's opaque pixels, as (x, y) with y up from its bottom row."""
    sheet = json.loads(Path(sheet_json).read_text())
    frame = sheet["frames"][FRAME]["frame"]
    image = Image.open(Path(sheet_json).with_name(sheet["meta"]["image"])).convert("RGBA")
    crop = image.crop((frame["x"], frame["y"], frame["x"] + frame["w"], frame["y"] + frame["h"]))
    return {
        (x, frame["h"] - 1 - y)
        for x in range(frame["w"])
        for y in range(frame["h"])
        if crop.getpixel((x, y))[3] >= 128
    }, frame["w"]


def outlines(pixels):
    """The pixels' outer and inner edges, chained into closed loops: each
    pixel's square goes clockwise (TrueType's outer direction, y up), and
    an edge two pixels share cancels out."""
    edges = set()
    for x, y in pixels:
        corners = [(x, y), (x, y + 1), (x + 1, y + 1), (x + 1, y)]
        for start, end in zip(corners, corners[1:] + corners[:1]):
            if (end, start) in edges:
                edges.remove((end, start))
            else:
                edges.add((start, end))
    following = {}
    for start, end in edges:
        assert start not in following, f"pixels touching only at a corner, at {start}"
        following[start] = end
    loops = []
    while following:
        start, point = next(iter(following.items()))
        loop = [start]
        del following[start]
        while point != start:
            loop.append(point)
            point = following.pop(point)
        loops.append([p for i, p in enumerate(loop) if not collinear(loop[i - 1], p, loop[(i + 1) % len(loop)])])
    return loops


def collinear(before, point, after):
    return (point[0] - before[0]) * (after[1] - point[1]) == (point[1] - before[1]) * (after[0] - point[0])


def main(font_in, sheet_json, font_out):
    font = TTFont(font_in)
    units = font["head"].unitsPerEm / FONT_SIZE
    pixels, width = opaque_pixels(sheet_json)

    pen = TTGlyphPen(None)
    for loop in outlines(pixels):
        pen.moveTo((round(loop[0][0] * units), round(loop[0][1] * units)))
        for x, y in loop[1:]:
            pen.lineTo((round(x * units), round(y * units)))
        pen.closePath()
    glyph = pen.glyph()
    glyph.recalcBounds(font["glyf"])

    font.setGlyphOrder(font.getGlyphOrder() + [GLYPH])
    font["glyf"][GLYPH] = glyph
    font["hmtx"][GLYPH] = (round(width * units) + FONT_PIXEL, 0)
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap[CODEPOINT] = GLYPH
    font.save(font_out)


if __name__ == "__main__":
    main(*sys.argv[1:])
