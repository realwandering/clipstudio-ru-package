"""Validate translations/ru.json.

Errors (exit 1): placeholders differ, key or value is not a string, the file is not sorted.
Warnings: line breaks or edge whitespace differ, a model artefact ("X = Y", a bare \\n),
no Cyrillic in a translation of English text.

    python tools/check.py [--strict] [path]
"""
import argparse
import json
import re
import sys

from common import CYRILLIC, PLACEHOLDER, RU_JSON


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('path', nargs='?', default=RU_JSON)
    ap.add_argument('--strict', action='store_true', help='treat warnings as errors')
    a = ap.parse_args()

    raw = open(a.path, encoding='utf-8').read()
    data = json.loads(raw)
    errors, warnings = [], []
    keys = list(data)
    if keys != sorted(keys):
        errors.append('keys are not sorted: run tools/merge.py with no input to rewrite the file')
    for k, v in data.items():
        if not isinstance(k, str) or not isinstance(v, str):
            errors.append(f'{k!r}: not a string')
            continue
        if PLACEHOLDER.findall(k) != PLACEHOLDER.findall(v):
            errors.append(f'{k!r}: placeholders {PLACEHOLDER.findall(k)} -> {PLACEHOLDER.findall(v)}')
        if k.count('\r\n') != v.count('\r\n'):
            warnings.append(f'{k[:60]!r}: {k.count(chr(13) + chr(10))} line breaks -> {v.count(chr(13) + chr(10))}')
        if re.search(r'(?<!\r)\n', v) and not re.search(r'(?<!\r)\n', k):
            warnings.append(f'{k[:60]!r}: bare \\n in translation')
        if '» = ' in v and '=' not in k:
            warnings.append(f'{k[:60]!r}: looks like a glossary line leaked in: {v[:60]!r}')
        if k[:len(k) - len(k.lstrip())] != v[:len(v) - len(v.lstrip())] or k[len(k.rstrip()):] != v[len(v.rstrip()):]:
            warnings.append(f'{k[:60]!r}: leading/trailing whitespace differs')
        if re.search('[A-Za-z]{3}', k) and not CYRILLIC.search(v) and not CYRILLIC.search(k):
            warnings.append(f'{k[:60]!r}: no Cyrillic in {v[:60]!r}')

    for w in warnings:
        print('warning:', w)
    for e in errors:
        print('error:', e)
    print(f'{len(data)} entries, {len(errors)} errors, {len(warnings)} warnings')
    sys.exit(1 if errors or (a.strict and warnings) else 0)


if __name__ == '__main__':
    main()
