"""anlz

Parses rekordbox analysis tags and cue entries.
"""

import struct

ANLZ_MAGIC = b"PMAI"
TAG_HEADER = 12
BEAT_SIZE = 8
GRID_TAG, GRID2_TAG = b"PQTZ", b"PQT2"


def tags(data):
    if data[:4] != ANLZ_MAGIC:
        return
    pos = struct.unpack_from(">I", data, 4)[0]
    while pos + TAG_HEADER <= len(data):
        kind = data[pos:pos + 4]
        header, length = struct.unpack_from(">II", data, pos + 4)
        if length < TAG_HEADER:
            return
        yield kind, pos, header, min(pos + length, len(data))
        pos += length


def entries(data, start, end, magic):
    pos = start
    while pos + TAG_HEADER <= end and data[pos:pos + 4] == magic:
        yield pos
        length = struct.unpack_from(">I", data, pos + 8)[0]
        if length < TAG_HEADER:
            return
        pos += length


def tag(kind, header, body=b""):
    size = TAG_HEADER + len(header)
    return kind + struct.pack(">II", size, size + len(body)) + header + body


def contents(path):
    try:
        with open(path, "rb") as f:
            return f.read()
    except OSError:
        return b""
