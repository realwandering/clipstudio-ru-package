"""Shared helpers for the maintainer tools."""
import json
import os
import re

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RU_JSON = os.path.join(REPO, 'translations', 'ru.json')

PLACEHOLDER = re.compile(r'%[-+ 0#]*\d*(?:\.\d+)?l*[sdfuxXcip%]')
CYRILLIC = re.compile('[\u0400-\u04FF]')

# Folders of an installation, relative to its root ("CLIP STUDIO 1.5"), by component.
RESOURCE_DIRS = {
    'paint': r'CLIP STUDIO PAINT\resource',
    'launcher': r'CLIP STUDIO\resource',
    'updater-paint': r'CLIP STUDIO PAINT\updater\resource',
    'updater-launcher': r'CLIP STUDIO\updater\resource',
}
PLUGIN_DIR = r'CLIP STUDIO PAINT\PlugIn\PAINT'


def load_ru(path=RU_JSON):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def save_ru(data, path=RU_JSON):
    data = {k: v for k, v in data.items() if k != v}
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        json.dump(data, f, ensure_ascii=False, indent=1, sort_keys=True)
        f.write('\n')


def install_path(root, rel):
    return os.path.join(root, *rel.split('\\'))
