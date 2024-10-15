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

SPRITE_COMP = 'SpriteComponent'
LOCATION_COMP = 'LocationComponent'
VERB_COMP = 'VerbComponent'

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
                                           'component': SPRITE_COMP,
                                           'data': {}, # Filled from Tiled data
                                           'name': name.strip()}
        elif current_entity_id:
            if isinstance(element, Paragraph):
                for child in element.children:
                    text = child.children           
                    if text.startswith('.'):             
                        if is_link_prop(text):
                            print('In', current_entity_id, 'LINK', text)
                            # pass
                        else:
                            if text == '.location':
                                entities[current_entity_id]['component'] = LOCATION_COMP
                            elif text == '.verb':
                                entities[current_entity_id]['component'] = VERB_COMP

                    # Copy current prop
                    entities[current_entity_id]['props'].append(
                        text.strip())
    return entities


def is_link_prop(prop):                    
    try:
        key, value = prop.split('=')
    except ValueError:
        return False

    try:
        int(value)
    except ValueError:
        return True

    return False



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
    locations = entities = rules = {}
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

            # FIXME Grab the first image for now 
            image_path = Path(location_images[0]['image'])
            locations[entity_id] = {"width": w, "height": h, "artworkUrl": image_path.name}

            # Extract all entity spawn points for this location             
            for props in location_objects['spawns']:
                entity_id2 = props['id']
                # if entities[entity_id]['component'] == LOCATION_COMP:
                #     #entities[entity_id]['data'] = {'top': 0, 'left': 0, 'width': 0, 'height': 0}
                if entities[entity_id2]['component'] == VERB_COMP:
                    entities[entity_id2]['data'] = {'name': content['name']}
                else:
                    entities[entity_id2]['data'] = {'name': content['name'], 'top': 0, 'left': 0, 'width': 0, 'height': 0, 'direction': 'East', 'status': 'Idle'}

            # Update *this* location
            entities[entity_id]['data'] = {'name': content['name'], 'top': 0, 'left': 0, 'width': 0, 'height': 0}

    with open(GAME_DIR.joinpath('Rules.md'), encoding='utf-8') as f:
        rules = parse_rules_markdown(f.read())

    world_source = template.render(entities=entities, rules=rules, locations=locations)
    output_path = OUTPUT_DIR.joinpath('World.elm')
    with open(output_path, 'w', encoding='utf-8') as f:
        f.write(world_source)
        print(f"Written {len(entities)} entities and {
              len(rules)} rules into {output_path} file.")
