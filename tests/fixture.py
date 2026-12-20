"""A synthetic Clip Studio resource file (no CELSYS data) and its expected translation.

    python tests/fixture.py OUT_DIR   writes source.bin, expected.bin and tr.json for core_test.ps1
"""
import json
import os
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'tools'))
import cspres  # noqa: E402

TR = {
    'File': 'Файл',
    'Edit': 'Правка',
    'Hello %s, %d files': 'Привет, %s, файлов: %d',
    'Line one\r\nLine two': 'Строка один\r\nСтрока два',
}


def tree():
    layout = struct.pack('>IIII', 16, 1, 2, 3)               # self-sized blob, like a dialog layout
    png = b'png_' + struct.pack('>I', 8) + b'\x89PNG\r\n\x1a\n'  # tagged image blob
    return ('n', [
        (1, ('n', [
            (1, ('s', b'File')),
            (2, ('s', b'Edit')),
            (3, ('s', 'Hello %s, %d files'.encode())),
            (7, ('s', b'')),
        ])),
        (2, ('n', [
            (1, ('s', 'Line one\r\nLine two'.encode())),
            (2, ('s', 'ファイル'.encode())),
            (3, ('b', layout)),
            (4, ('b', png)),
            (5, ('s', b'Untranslated text')),
        ])),
    ])


REST = [(2, b'\x00\x00\x00\x10' + b'\x01' * 12), (3, b'\x00' * 24)]


def source():
    return cspres.dumps(tree(), REST)


def expected():
    return cspres.dumps(cspres.replace(tree(), TR.get), REST)


if __name__ == '__main__':
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    open(os.path.join(out, 'source.bin'), 'wb').write(source())
    open(os.path.join(out, 'expected.bin'), 'wb').write(expected())
    with open(os.path.join(out, 'tr.json'), 'w', encoding='utf-8') as f:
        json.dump(TR, f, ensure_ascii=False, indent=1)
