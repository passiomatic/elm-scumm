import os
import marko
from pathlib import Path
from marko.block import Heading, Paragraph
from jinja2 import Environment, FileSystemLoader

env = Environment(loader=FileSystemLoader(searchpath=os.getcwd()))
template = env.get_template('./templates/entities.txt')

HEADING_LEVELS = [1, 2]
INPUT_DIR = Path('./game')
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
                        entities[current_entity_id]['props'].append(text)
                    else:
                        if text.strip():
                            entities[current_entity_id]['description'].append(
                                text.strip())

    return entities


if __name__ == "__main__":
    with open(INPUT_DIR.joinpath('Entities.md'), encoding='utf-8') as f:
        parsed_entities = parse_entries_markdown(f.read())
        entities = template.render(entities=parsed_entities)
        print(entities)
        output_path = OUTPUT_DIR.joinpath('World.elm')
        with open(output_path, 'w', encoding='utf-8') as f:
            f.write(entities)
            print(f"Written {output_path} file.")
