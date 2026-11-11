"""Converts a .wimpy room file into this repo's JSON Scene format
(Engine.Scene.codec's own shape, see src/Engine/Scene.elm), applying
the same field conversions Bank.json/AStreet.json already went
through: hex colors, {x,y} positions, hotspot corner-pair -> rect,
explicit "kind", zsort -> zOrder, a background/layer as one sprite
sheet frame name (`layer_name`), lights normalized into Engine.Scene's `Light` shape
(`convert_light`). Reproduces every committed delores/Scenes/*.json from
its .wimpy in DeloresDev's `Wimpy/` byte-for-byte, but for the close-ups'
hand-added `"closeUp": true` (Book, Newspaper) and the hand-made
Assignment.json, which has no .wimpy.

An object's `usepos2`/`usedir2`, where DeloresDev's photo verb shoots
it from, becomes a Spot object of its own, `<name>PhotoSpot`
(`photo_spot`), DeloresDev's other way to give one.

Fields nothing in Engine.Scene decodes yet (loop) are kept verbatim in
the output JSON rather than stripped -- matching this codebase's
convention of leaving genuinely-undecoded fields in place rather than
guessing what to do with them ahead of need.

The Vista's valley objects are moved where DeloresDev draws them
(`LAYER_OBJECT_SHIFTS`).

Usage: python3 convert_wimpy.py ../DeloresDev/Wimpy/Room.wimpy delores/Scenes/Room.json
"""

import json
import re
import sys
from collections import OrderedDict

from wimpy_parser import parse_wimpy

# How far DeloresDev draws the objects of a scene's layer from where its
# .wimpy puts them, by (scene, layer zsort): the art and the hotspots move,
# the use positions don't (a use position is relative, so it takes the
# opposite shift), nor do the photo spots.
#
# The Vista's valley (parallax 0.75): measured against the real game, in
# screenshots of DeloresDev 1.0.6 with the camera at x 68 and at x 462,
# its props are drawn 59 px left of their .wimpy position at both (the
# mansion pixel-exact at -59, the radio tower light and call letters at
# -58), while the valley art is exactly where its parallax puts it. No
# rule from the data explains it: MainStreet's stars, on its sky, are
# drawn exactly at their position. DeloresDev's code most likely
# corrects the Vista on its own.
LAYER_OBJECT_SHIFTS = {("Vista", 2): -59}


def color_to_hex(s):
    """"{r,g,b,a}" -> "#rrggbbaa", matching Engine.Helpers.colorToString
    exactly: floor(channel * 256), or 255 if channel >= 1."""
    inner = s.strip("{}")
    r, g, b, a = [float(x) for x in inner.split(",")]

    def byte(f):
        v = 255 if f >= 1 else int(f * 256)
        return format(v, "02x")

    return "#" + byte(r) + byte(g) + byte(b) + byte(a)


def vec2(t):
    x, y = t
    return OrderedDict([("x", x), ("y", y)])


def point(value):
    """A .wimpy point: a `(x,y)` tuple, or, in a few hand-edited objects
    (PostOffice's stars), a `"{x,y}"` string."""
    if isinstance(value, str):
        x, y = value.strip("{}").split(",")
        return int(x), int(y)
    return value


def strip_dir(s):
    """"DIR_BACK" -> "Back", matching Engine.Direction.codec's own
    enum strings exactly."""
    return s.replace("DIR_", "").capitalize()


def layer_name(value):
    """A .wimpy background or layer `name`: one frame name, or a list of
    frames DeloresDev places side by side, split only because its sheets
    stay within about 2048 px. Here a layer is always one frame:
    `stitch_layers.py` joins a list into the frame this returns, the
    pieces' name without `_left`/`_right` (`["hills_left",
    "hills_right"]` -> "hills")."""
    if not isinstance(value, list):
        return value
    if len(value) == 1:
        return value[0]
    stems = {re.sub(r"_(left|right)$", "", name) for name in value}
    if len(stems) != 1:
        raise ValueError(f"can't name the joined layer {value}: its pieces aren't <name>_left and <name>_right")
    return stems.pop()


def parallax(value):
    """A layer's `parallax`: a plain number stays one (Engine.Scene reads
    it as `(p, 1)`, as TWP does); an `(x,y)` pair (CityHall, BookStore)
    becomes `{x, y}`."""
    if isinstance(value, (list, tuple)):
        return vec2(value)
    return value


def convert_layer(layer):
    return OrderedDict(
        [
            ("name", layer_name(layer["name"])),
            ("parallax", parallax(layer["parallax"])),
            ("zOrder", layer["zsort"]),
        ]
    )


def convert_hotspot(corners):
    """`hotspot` is a *local*, object-relative offset -- no `room_height`
    needed, unlike `position`. Bakes in two things at once, both
    previously done at runtime in Elm:
      - the flat `{x,y,width,height}` shape `Geometry.rectCodec` (what
        `ObjectEntry.hotspot` actually decodes with) expects -- this
        function used to emit a *nested* `{"position": {x,y}, ...}`
        shape instead, a real, separate, pre-existing bug: every
        already-committed JSON file has the flat shape (hand-fixed at
        some point after this script was written), so running this
        script fresh would have produced hotspot data that silently
        fails to decode.
      - `Engine.Actor.toAdditiveHotspot`'s own transform (`y = -(y +
        height)`), converting the raw floor-up local rect into the
        plain top-down-additive rect `Actor.hotspot`/`absHotspot`
        already expect, so nothing needs to flip it again at runtime.
    """
    (min_x, min_y), (max_x, max_y) = corners
    width = max_x - min_x
    height = max_y - min_y
    return OrderedDict(
        [
            ("x", min_x),
            ("y", -(min_y + height)),
            ("width", width),
            ("height", height),
        ]
    )


def convert_animation(anim):
    out = OrderedDict()
    # `loop`/`layer` on an animation entry are real, undecoded fields --
    # kept verbatim, same as Bank.json's own trashcanFire/star* entries.
    if "loop" in anim:
        out["loop"] = anim["loop"]
    if "layer" in anim:
        out["layer"] = anim["layer"]
    out["name"] = anim["name"]
    frames = list(anim.get("frames", []))
    offsets = [point(o) for o in anim.get("offsets", [])]
    if any(offset != (0, 0) for offset in offsets):
        # Engine.Animation keeps frame offsets on layers only, so an
        # animation that moves its frames (Nickel's typewriterPaper, the
        # only one in DeloresDev) becomes one layer named after it, with
        # y flipped top-down, as convert_animation.py flips a costume's.
        out["layers"] = [OrderedDict([
            ("name", anim["name"]),
            ("frames", frames),
            ("offsets", [vec2((x, -y)) for x, y in offsets]),
        ])]
    else:
        out["frames"] = frames
    return out


def convert_object(obj, room_height, room_name):
    out = OrderedDict()
    # The scene layer the object is drawn on, by its zsort (the sky's stars).
    if "layer" in obj:
        out["layer"] = obj["layer"]
    out["name"] = obj["name"]

    if "prop" in obj:
        kind = "Prop"
    elif "spot" in obj:
        kind = "Spot"
    elif "trigger" in obj:
        kind = "Trigger"
    else:
        kind = "Default"
    out["kind"] = kind

    if "usedir" in obj:
        out["useDirection"] = strip_dir(obj["usedir"])
    if "zsort" in obj:
        out["zOrder"] = obj["zsort"]
    if "animations" in obj:
        out["animations"] = [convert_animation(a) for a in obj["animations"]]
    if "hotspot" in obj:
        out["hotspot"] = convert_hotspot(obj["hotspot"])

    # `position` is authored floor-up (height above the floor) -- bakes in
    # `Engine.Scene.objectPositionY`'s own `room_height - y` flip, once,
    # here, so `ObjectEntry.position.y` is already plain top-down room
    # space (`Actor.position`'s own convention) by the time Elm decodes it.
    pos_x, pos_y = point(obj["pos"])
    out["position"] = vec2((pos_x, room_height - pos_y))

    if "usepos" in obj:
        # A local, object-relative offset (like `hotspot`) -- bakes in
        # `Engine.Actor.toAdditiveOffset`'s own `y = -y`, no `room_height`
        # needed.
        use_x, use_y = obj["usepos"]
        out["usePosition"] = vec2((use_x, -use_y))

    shift = LAYER_OBJECT_SHIFTS.get((room_name, obj.get("layer")))
    if shift is not None:
        out["position"] = vec2((pos_x + shift, room_height - pos_y))
        if "usePosition" in out:
            out["usePosition"] = vec2((use_x - shift, -use_y))
    return out


def photo_spot(obj, room_height):
    """The Spot an object's `usepos2`/`usedir2` stand for, `<name>PhotoSpot`,
    or None. DeloresDev's photo verb walks to `usepos2`, then faces
    `usedir2`; failing that, to the room's `<key>PhotoSpot`
    (`Inventory.dinky:147-157`). `usepos2` is object-relative and floor-up,
    as `usepos` is."""
    if "usepos2" not in obj:
        return None
    pos_x, pos_y = point(obj["pos"])
    use_x, use_y = obj["usepos2"]
    out = OrderedDict()
    out["name"] = obj["name"] + "PhotoSpot"
    out["kind"] = "Spot"
    if "usedir2" in obj:
        out["useDirection"] = strip_dir(obj["usedir2"])
    out["position"] = vec2((pos_x + use_x, room_height - pos_y - use_y))
    return out


def color_to_hex_opaque(s):
    """`color_to_hex` with an opaque alpha byte -- a light's own `color1`/
    `color2` alpha is always 0 in every real room (61/61 lights), unused,
    so it's replaced rather than baked into the JSON as a misleading
    "fully transparent". `#rrggbbff` is what Scene Studio's encoder
    writes, so a downloaded scene diffs only where it was edited."""
    return color_to_hex(s)[:7] + "ff"


def convert_light(light, room_height):
    """Normalizes one `.wimpy` light into Engine.Scene's `Light` shape:
      - `pos` -> `position`, floor-up flipped to top-down (`room_height -
        y`), same as `convert_object`'s own `position`.
      - `color1` -> `color`, opaque hex (`color_to_hex_opaque`).
      - `color2`/`rate` -> one optional `flicker`, only when `rate > 0` --
        the two never appear without each other in any real room (only
        the two trashcan-fire lights, AStreet 0 and Bank 4, use them).
      - `clipping` -> an optional, pos-relative rect, via
        `convert_hotspot` (same floor-up, pos-relative corner pair as a
        hotspot); `((0,0),(0,0))` is the "no clipping" sentinel, omitted.
      - `iradius`/`oradius` -> `innerRadius`/`outerRadius`, unchanged.
    """
    out = OrderedDict()
    out["id"] = light["id"]
    pos_x, pos_y = light["pos"]
    out["position"] = vec2((pos_x, room_height - pos_y))
    out["color"] = color_to_hex_opaque(light["color1"])
    out["innerRadius"] = light["iradius"]
    out["outerRadius"] = light["oradius"]
    if light["rate"]:
        out["flicker"] = OrderedDict(
            [("color", color_to_hex_opaque(light["color2"])), ("rate", light["rate"])]
        )
    (min_x, min_y), (max_x, max_y) = light["clipping"]
    if (min_x, min_y, max_x, max_y) != (0, 0, 0, 0):
        out["clipping"] = convert_hotspot(light["clipping"])
    return out


def format_coord(n):
    """Real walkbox/scaling coordinates are always whole numbers in every
    room checked (Diner/Bank/AStreet/MainStreet) -- printed without a
    trailing ".0" to match the source `.wimpy` strings' own formatting
    exactly, rather than silently reformatting them."""
    return str(int(n)) if float(n).is_integer() else str(n)


def flip_scaling_entry(entry, room_height):
    """Normalizes one `"<scale>@<y>"` scaling breakpoint's own floor-up
    `y` into this codebase's top-down convention (`room_height - y`)
    *once*, here -- `Engine.Scene.parseScaling` used to redo this same
    flip on every single call instead (once per rendered actor, every
    frame, the worst-offending case of this whole Y-flip inconsistency).
    `scale` itself is untouched -- only the calibration point's own `y`
    needs normalizing, same "leave the rest of the string alone" approach
    `flip_polygon_y` already established for walkboxes."""
    scale_str, y_str = entry.split("@")
    return f"{scale_str}@{format_coord(room_height - float(y_str))}"


def convert_scaling(entries, room_height):
    """Most rooms' `scaling` is a flat list of `"<scale>@<y>"` strings,
    each flipped via `flip_scaling_entry`. MainStreet's is a list of
    zones instead (`[{scaling: [...]}, {trigger: "scalingBank", scaling:
    [...]}...]`): the first is the room's base curve, the others apply
    while an actor is inside the named trigger object. Each zone keeps its
    own keys; only its nested `scaling` strings are flipped, the same way.
    """
    if all(isinstance(entry, str) for entry in entries):
        return [flip_scaling_entry(entry, room_height) for entry in entries]

    def convert_zone(zone):
        out = OrderedDict(zone)
        out["scaling"] = [flip_scaling_entry(entry, room_height) for entry in zone["scaling"]]
        return out

    return [convert_zone(zone) for zone in entries]


def coord_number(n):
    """A coordinate as a JSON number: an int when it's whole (every real
    walkbox coordinate so far), a float otherwise."""
    f = float(n)
    return int(f) if f.is_integer() else f


def flip_polygon_y(polygon, room_height):
    """Turns a "(x,y);(x,y);..." polygon string into a list of {x, y}
    points, the same shape as every other point in the scene JSON
    (decoded by `AltMath.Vector2.Extra.codec`, so Engine.Walkbox has
    nothing to parse). Y is flipped from DeloresDev's floor-up
    convention into this codebase's top-down one (`room_height - y`),
    once, here, at conversion time."""
    points = []
    for point in polygon.split(";"):
        x, y = point.strip("()").split(",")
        points.append(vec2((coord_number(x), coord_number(room_height - float(y)))))
    return points


def convert_walkbox(walkbox, room_height):
    out = OrderedDict()
    # `name` is optional in the real source too -- confirmed directly
    # against BookStore.wimpy, where only the ladder/backroom walkboxes
    # `walkboxHidden(...)` actually toggles carry one (e.g. "upperLadder0",
    # "backroom"); most walkboxes in most rooms have none at all.
    if "name" in walkbox:
        out["name"] = walkbox["name"]
    out["polygon"] = flip_polygon_y(walkbox["polygon"], room_height)
    return out


def convert(source):
    room_height = source["room_size"][1]

    out = OrderedDict()
    # Some rooms have none (the Bathroom, whose script sets it on every
    # entry; the close-ups): white, which leaves the art as it is. Our
    # choice: DeloresDev's own default isn't known.
    out["ambientLight"] = color_to_hex(source["ambient_light"]) if "ambient_light" in source else "#ffffffff"
    out["background"] = layer_name(source["background"])
    out["name"] = source["name"]
    out["pixelScale"] = source["room_scale"]
    out["sheet"] = source["sheet"]
    out["layers"] = [convert_layer(l) for l in source.get("layers", [])]
    if "lights" in source:
        out["lights"] = [convert_light(l, room_height) for l in source["lights"]]
    out["objects"] = [
        converted
        for o in source["objects"]
        for converted in [convert_object(o, room_height, source["name"]), photo_spot(o, room_height)]
        if converted is not None
    ]
    # room_bounds dropped: DeloresDev's camera stays inside it, which isn't
    # supported yet (design/Unimplemented.md, "Camera bounds").
    out["size"] = vec2(source["room_size"])
    out["scaling"] = convert_scaling(source.get("scaling", []), room_height)
    out["walkboxes"] = [convert_walkbox(w, room_height) for w in source.get("walkboxes", [])]
    return out


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print("Usage: python3 convert_wimpy.py path/to/Room.wimpy path/to/Room.json", file=sys.stderr)
        sys.exit(1)

    in_path, out_path = sys.argv[1], sys.argv[2]
    with open(in_path) as f:
        text = f.read()
    source = parse_wimpy(text)
    result = convert(source)

    with open(out_path, "w") as f:
        json.dump(result, f, indent=4)
        f.write("\n")
    print(f"wrote {out_path}")
