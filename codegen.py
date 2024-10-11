#!/usr/bin/env python3
import os
import marko
import json
from pathlib import Path
from marko.block import Heading, Paragraph
from jinja2 import Environment, FileSystemLoader
import tiled

env = Environment(loader=FileSystemLoader(searchpath=os.getcwd()))
template = env.get_template('./templates/world.txt')

RULE_PREFIXES = ('ON:', 'IF:', 'DO:', 'on:', 'if:', 'do:')
HEADING_LEVELS = [1, 2]
GAME_DIR = Path('./game')
OUTPUT_DIR = Path('./src')


def parse_entries_markdown(text):
    parsed = marko.parse(text)

    entities = {}
    current_entity_id = None

    for element in parsed.children:
        if isinstance(element, Heading) and (element.level in HEADING_LEVELS):
            entity = element.children[0].children
            try:
                # CAVE_ENTRANCE: Entrance to a cave
                current_entity_id, name = entity.split(':', 1)
            except ValueError:
                # CAVE_ENTRANCE
                current_entity_id = name = entity
            entities[current_entity_id] = {'props': [],
                                           'description': [],
                                           'name': name.strip()}
        elif current_entity_id:
            if isinstance(element, Paragraph):
                for child in element.children:
                    text = child.children
                    if text.startswith('.'):
                        entities[current_entity_id]['props'].append(
                            text.strip())
                    else:
                        if text.strip():
                            entities[current_entity_id]['description'].append(
                                text.strip())

    return entities


def parse_rules_markdown(text):
    parsed = marko.parse(text)

    rules = {}
    current_rule_id = None

    for element in parsed.children:
        if isinstance(element, Heading) and (element.level in HEADING_LEVELS):
            current_rule_id = element.children[0].children
            rules[current_rule_id] = {'props': [],
                                      'narrative': []}
        elif current_rule_id:
            if isinstance(element, Paragraph):
                for child in element.children:
                    text = child.children
                    if text.startswith(RULE_PREFIXES):
                        rules[current_rule_id]['props'].append(text)
                    else:
                        if text.strip():
                            rules[current_rule_id]['narrative'].append(
                                text.strip())

    return rules


def parse_tiled_objects(filename):
    objects = []
    w = h = 0
    with open(filename) as infile:
        data = json.load(infile)
        objects = tiled.get_object_layers(data)
        images = tiled.get_image_layers(data)
        w = data['tilewidth'] * data['width']
        h = data['tileheight'] * data['height']
    return objects, images, w, h


def is_location(content):
    return '.location' in content['props']


if __name__ == "__main__":
    entities = rules = []
    locations = {}
    with open(GAME_DIR.joinpath('Entities.md'), encoding='utf-8') as f:
        entities = parse_entries_markdown(f.read())

    for entity_id, content in entities.items():
        if is_location(content):
            try:
                location_objects, location_images, w, h = parse_tiled_objects(
                    GAME_DIR.joinpath(f"{entity_id.lower()}.tmj"))
            except IOError:
                print(f"WARNING: could not find Tiled file for {entity_id} location, skipped")
                continue

            # print(location_objects)
            # print(location_images)            
            image_path = Path(location_images[0]['image'])
            locations[entity_id] = {"width": w, "height": h, "artworkUrl": image_path.name}
            #content.update(location_objects)

    with open(GAME_DIR.joinpath('Rules.md'), encoding='utf-8') as f:
        rules = parse_rules_markdown(f.read())

    world_source = template.render(entities=entities, rules=rules, locations=locations)
    output_path = OUTPUT_DIR.joinpath('World.elm')
    with open(output_path, 'w', encoding='utf-8') as f:
        f.write(world_source)
        print(f"Written {len(entities)} entities and {
              len(rules)} rules into {output_path} file.")
