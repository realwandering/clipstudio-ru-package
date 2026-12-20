"""Merge translated JSON maps ({"English": "Русский"}) into translations/ru.json.

Entries whose placeholders differ from the source are refused and listed.
With no input files it only rewrites ru.json sorted.

    python tools/merge.py new1.json [new2.json ...] [--overwrite]
"""
import argparse
import json

from common import PLACEHOLDER, load_ru, save_ru


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('inputs', nargs='*')
    ap.add_argument('--overwrite', action='store_true', help='replace translations that already exist')
    a = ap.parse_args()

    ru = load_ru()
    added = changed = refused = 0
    for path in a.inputs:
        with open(path, encoding='utf-8') as f:
            new = json.load(f)
        for k, v in new.items():
            if PLACEHOLDER.findall(k) != PLACEHOLDER.findall(v):
                print(f'refused {k[:60]!r}: placeholders differ')
                refused += 1
                continue
            if k in ru and not a.overwrite:
                continue
            if k in ru and ru[k] != v:
                changed += 1
            elif k not in ru:
                added += 1
            ru[k] = v
    save_ru(ru)
    print(f'added {added}, changed {changed}, refused {refused}; ru.json has {len(ru)} entries')


if __name__ == '__main__':
    main()
