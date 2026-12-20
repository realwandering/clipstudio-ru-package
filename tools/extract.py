"""List the English strings of an installed Clip Studio that ru.json does not translate yet.

Run it after a Clip Studio update. It reads the English resources of Paint, the launcher,
the updater and the filter plug-ins, skips what must stay as is (identifiers, URLs, paths,
licence texts, strings the Japanese edition leaves in English) and splits the rest into
short UI terms and longer texts:

    python tools/extract.py "C:\\Program Files\\CELSYS\\CLIP STUDIO 1.5" -o todo.json

todo.json: {"terms": [...], "long": [...]}. Translate them (terms by hand or with a strong
model, long texts with tools/mt_translate.py), then add them with tools/merge.py.
Use the original English files: run it before installing the patch or after restoring.
"""
import argparse
import glob
import json
import os
import re
import sys

import cspres
from common import CYRILLIC, PLUGIN_DIR, RESOURCE_DIRS, install_path, load_ru

LICENCE = re.compile(r'Copyright|Permission is hereby|THE SOFTWARE IS PROVIDED|License')


def is_identifier(s):
    if s.startswith(('http://', 'https://')):
        return True
    return bool(re.fullmatch(r'[\w.\-/:%]+', s) and ('_' in s or '/' in s or re.search(r'\.\w{2,4}$', s)))


def is_term(s):
    t = s.rstrip()
    return (len(s) <= 48 and len(s.split()) <= 7 and '\n' not in s
            and not (t.endswith('.') and not t.endswith('...')) and not t.endswith(('!', '?')))


def resource_strings(root):
    """Yield English strings that the Japanese edition changes (so they are UI text)."""
    for rel in RESOURCE_DIRS.values():
        base = install_path(root, rel)
        en, ja = os.path.join(base, 'english'), os.path.join(base, 'japanese')
        if not os.path.isdir(en):
            continue
        for name in sorted(os.listdir(en)):
            tree, _ = cspres.load(os.path.join(en, name))
            jaj = {}
            if os.path.exists(os.path.join(ja, name)):
                jaj = dict(cspres.walk(cspres.load(os.path.join(ja, name))[0]))
            for path, s in cspres.walk(tree):
                if jaj and jaj.get(path) == s:
                    continue
                yield s.decode('utf-8')


def plugin_strings(root):
    try:
        import pestr
    except ImportError:
        print('pefile is not installed: plug-in strings skipped (pip install pefile)', file=sys.stderr)
        return
    for dll in sorted(glob.glob(os.path.join(install_path(root, PLUGIN_DIR), '*.dll'))):
        yield from pestr.strings(dll)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('root', help='installation folder, the one that holds "CLIP STUDIO PAINT"')
    ap.add_argument('-o', '--out', default='todo.json')
    a = ap.parse_args()

    ru = load_ru()
    seen, terms, long_ = set(), [], []
    total = translated = cyr = 0
    for s in list(resource_strings(a.root)) + list(plugin_strings(a.root)):
        if s in seen or not re.search('[A-Za-z]{2}', s):
            continue
        seen.add(s)
        if CYRILLIC.search(s):
            cyr += 1
        if is_identifier(s) or (LICENCE.search(s) and len(s) > 300):
            continue
        total += 1
        if s in ru:
            translated += 1
            continue
        (terms if is_term(s) else long_).append(s)

    if cyr:
        print(f'warning: {cyr} strings already contain Cyrillic: these files are translated, '
              'restore the originals first', file=sys.stderr)
    with open(a.out, 'w', encoding='utf-8', newline='\n') as f:
        json.dump({'terms': terms, 'long': long_}, f, ensure_ascii=False, indent=1)
    print(f'{total} UI strings, {translated} translated, {len(terms)} new terms, {len(long_)} new texts -> {a.out}')


if __name__ == '__main__':
    main()
