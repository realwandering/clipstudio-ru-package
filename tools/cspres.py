"""Read and write Clip Studio language resource files (resource/<language>/<GUID>).

Layout, all integers big-endian u32:
  header   count, then (id, offset, length) * count; offsets are absolute
  section1 a tree. A table node is count, then (id, offset, length) * count, children
           contiguous right after the table. A string leaf is length + UTF-8 bytes.
           Anything else (dialog layouts, PNG images) is an opaque blob.
  others   copied unchanged; they are identical across languages.

installer/CspPatch.cs implements the same rules; the two must agree byte for byte.
"""
import struct

__all__ = ['load', 'save', 'dumps', 'walk', 'replace', 'blobs']


def _u32(d, o):
    return struct.unpack_from('>I', d, o)[0]


def _parse(d, o, ln):
    """('n', [(id, child)]) for a table, ('s', bytes) for a string, ('b', bytes) for a blob."""
    if ln >= 4:
        c = _u32(d, o)
        if c > 0 and 4 + 12 * c <= ln:
            ents = [struct.unpack_from('>III', d, o + 4 + 12 * i) for i in range(c)]
            pos = o + 4 + 12 * c
            ok = True
            for _, eo, el in ents:
                if eo != pos:
                    ok = False
                    break
                pos += el
            if ok and pos == o + ln:
                return ('n', [(i, _parse(d, eo, el)) for i, eo, el in ents])
        if c == ln - 4:
            return ('s', d[o + 4:o + ln])
    return ('b', d[o:o + ln])


def loads(data):
    """Parse file bytes into (tree, other_sections)."""
    n = _u32(data, 0)
    secs = [struct.unpack_from('>III', data, 4 + 12 * i) for i in range(n)]
    _, so, sl = secs[0]
    tree = _parse(data, so, sl)
    rest = [(i, data[o:o + l]) for i, o, l in secs[1:]]
    return tree, rest


def load(path):
    with open(path, 'rb') as f:
        return loads(f.read())


def _ser(node, base):
    kind, v = node
    if kind == 's':
        return struct.pack('>I', len(v)) + v
    if kind == 'b':
        return v
    pos = base + 4 + 12 * len(v)
    table, bodies = b'', []
    for i, ch in v:
        b = _ser(ch, pos)
        table += struct.pack('>III', i, pos, len(b))
        bodies.append(b)
        pos += len(b)
    return struct.pack('>I', len(v)) + table + b''.join(bodies)


def dumps(tree, rest):
    n = 1 + len(rest)
    hdr = 4 + 12 * n
    secs = [(1, _ser(tree, hdr))] + list(rest)
    out, pos = struct.pack('>I', n), hdr
    for i, b in secs:
        out += struct.pack('>III', i, pos, len(b))
        pos += len(b)
    return out + b''.join(b for _, b in secs)


def save(path, tree, rest):
    data = dumps(tree, rest)
    with open(path, 'wb') as f:
        f.write(data)
    return data


def walk(node, path=()):
    """Yield (path, bytes) for every string leaf."""
    kind, v = node
    if kind == 's':
        yield path, v
    elif kind == 'n':
        for i, ch in v:
            yield from walk(ch, path + (i,))


def blobs(node, path=()):
    kind, v = node
    if kind == 'b':
        yield path, v
    elif kind == 'n':
        for i, ch in v:
            yield from blobs(ch, path + (i,))


def replace(node, translate):
    """Return a copy of the tree with every string s replaced by translate(s) (None keeps it)."""
    kind, v = node
    if kind == 's':
        t = translate(v.decode('utf-8'))
        return ('s', t.encode('utf-8')) if t is not None else node
    if kind == 'b':
        return node
    return ('n', [(i, replace(ch, translate)) for i, ch in v])
