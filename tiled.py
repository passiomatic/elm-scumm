#!/usr/bin/env python3
from functools import partial
# from optparse import OptionParser, make_option

# Tiled render order
RIGHT_DOWN, RIGHT_UP, LEFT_DOWN, LEFT_UP = "right-down", "right-up", "left-down", "left-up"
FLIP_Y = False

# Serializers for basic Elm types


def serialize_string(v):
    return '"%s"' % v


def serialize_float(v):
    return '%f' % v


def serialize_int(v):
    return '%d' % v


def serialize_bool(v):
    return "True" if v else "False"

# Collection/aggregated types


def serialize_list(fields):
    return "[ " + ", ".join(map(str, fields)) + " ]"


def serialize_record(fields):
    l = ["%s = %s" % (k, serialize_value(v)) for (k, v) in fields.items()]
    return "{ " + ", ".join(l) + "}"


def serialize_ctor(type_, fields):
    l = ["%s" % serialize_value(field) for field in fields]
    return type_ + " " + " ".join(l)


def serialize_tuple(values):
    l = [serialize_value(v) for v in values]
    return "( " + ", ".join(l) + " )"

# Pass value as-is


class Identity(object):
    def __init__(self, v):
        self.v = v

    def __str__(self):
        return self.serialize('')

    def serialize(self, _):
        return self.v

# 2D vector


class Vec2(object):
    def __init__(self, v):
        self.v = v

    def serialize(self, _):
        x, y = self.v
        return 'vec2 %d %d' % (x, y)

    def __str__(self):
        return self.serialize('')

# The top serializer, this calls all the serializers above.
#   Lists, records and tuple serializers can also call
#   serialize_value() for each element


def serialize_value(v):
    t = type(v)
    if t == str:
        serializer = serialize_string
    elif t == int:
        serializer = serialize_int
    elif t == float:
        serializer = serialize_float
    elif t == list:
        serializer = serialize_list
    elif t == bool:
        serializer = serialize_bool
    elif t == tuple:
        serializer = serialize_tuple
    elif t == dict:
        serializer = serialize_record
    # Special serializers
    elif t in (Identity, Vec2):
        serializer = v.serialize
    else:
        raise TypeError(f"Cannot find serializer for given type {t}")

    return serializer(v)

# -------------
# Tiled stuff
# -------------


def get_objects_layer(level, objects):

    # Convert size in pixels
    level_w = level['width'] * level['tilewidth']
    level_h = level['height'] * level['tileheight']
    order = level['renderorder']

    def get_object(object):
        # Try name or fallback to id
        object_id = object['name'] or str(object['id'])

        # Check object type
        if "polyline" in object:
            origin_x, origin_y = convert_point_position(
                level_w, level_h, object['x'], object['y'])
            converter = partial(convert_polygon_position, origin_x, origin_y)

            # Convert a polyline into a list of segments, e.g.:
            #   A three point A-B-C polyline becomes two A-B and B-C segments

            points = []
            start_point = object['polyline'][0]
            for point in object['polyline'][1:]:
                p1 = Vec2(converter(start_point['x'], start_point['y']))
                p2 = Vec2(converter(point['x'], point['y']))
                points.append({'p1': p1, 'p2': p2})
                start_point = point

            return points

        elif "polygon" in object:    
            origin_x, origin_y = convert_point_position(
                level_w, level_h, object['x'], object['y'])
            converter = partial(convert_polygon_position, origin_x, origin_y)

            points = []
            for point in object['polygon']:
                p = Vec2(converter(point['x'], point['y']))
                points.append(p)

            return points

        # A point is intended as spawn position for an entity

        elif "point" in object:            
            p = convert_point_position(
                level_w, level_h, object['x'], object['y'])
            return [{'x': p[0], 'y': p[1]}]

        # At last assume a rectangle object

        else:
            origin_x, origin_y = convert_rect_position(
                order, level_w, level_h, object['width'], object['height'], object['x'], object['y'])
            w = object['width']
            h = object['height']
            return [{'top': origin_x, 'left': origin_y,  "width": int(w),  'height': int(h), 'id': object_id}]

    all_objects = []
    for object in objects:
        all_objects.extend(get_object(object))

    return all_objects

def get_object_layers(data):
    object_layers = filter(is_visible, filter(
        is_object_layer, data['layers']))
    objects = {layer['name'].lower(): get_objects_layer(
        data, layer['objects']) for layer in object_layers}
    return objects

def get_image_layers(data):
    image_layers = filter(is_visible, filter(
        is_image_layer, data['layers']))
    return list(image_layers)

def is_object_layer(layer):
    return layer['type'] == "objectgroup"

def is_image_layer(layer):
    return layer['type'] == "imagelayer"

def is_visible(layer):
    return layer['visible'] is True


def convert_point_position(_, level_h, x, y):
    # Just flip Y axis
    return x, level_h - y if FLIP_Y else y 



def convert_rect_position(order, _, level_h, w, h, x, y):
    """Convert from rect top left coordinates (used in right-down render order) to level "midpoint" coordinates"""
    if order == RIGHT_DOWN:
        return x, level_h - y if FLIP_Y else y 
    else:
        raise ValueError("Unsupported rendering order " + order)


def convert_polygon_position(origin_x, origin_y, x, y):
    """Convert from relative polygon coordinates to level absolute coordinates"""
    # X and Y are relative to origin
    if FLIP_Y:
        return origin_x + x, origin_y - y

    return origin_x + x, origin_y + y