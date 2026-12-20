"""Read RT_STRING tables of one language from PE files (the filter plug-ins keep their
names there; English is language 0x09). Uses pefile, so it runs on any OS."""
import struct

import pefile

RT_STRING = 6
ENGLISH = 0x09


def read_blocks(path, lang=ENGLISH):
    """Return {block_id: [16 strings]} for the blocks present in `lang`."""
    pe = pefile.PE(path, fast_load=True)
    pe.parse_data_directories(directories=[pefile.DIRECTORY_ENTRY['IMAGE_DIRECTORY_ENTRY_RESOURCE']])
    blocks = {}
    for t in getattr(getattr(pe, 'DIRECTORY_ENTRY_RESOURCE', None), 'entries', []):
        if t.id != RT_STRING:
            continue
        for blk in t.directory.entries:
            for lg in blk.directory.entries:
                if lg.id != lang:
                    continue
                d = pe.get_data(lg.data.struct.OffsetToData, lg.data.struct.Size)
                strs, o = [], 0
                for _ in range(16):
                    if o + 2 > len(d):
                        strs.append('')
                        continue
                    n = struct.unpack_from('<H', d, o)[0]
                    o += 2
                    strs.append(d[o:o + 2 * n].decode('utf-16-le'))
                    o += 2 * n
                blocks[blk.id] = strs
    pe.close()
    return blocks


def strings(path, lang=ENGLISH):
    return [s for v in read_blocks(path, lang).values() for s in v if s]
