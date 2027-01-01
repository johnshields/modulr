"""Brings a rekordbox USB's export.pdb in line with its exportLibrary.db, so
rekordbox, older players and Modulr all list the same playlists and tracks.

The file is edited in place the way rekordbox edits it: rows are added to
pages with room, removed rows are marked absent, and every page touched
records the edit. Nothing outside the tables written here is changed. The
layout follows Deep Symmetry's crate-digger analysis.
"""
import struct

from .usb import (GROUP_SIZE, HEAP_START, INDEX_PAGE, KEYS, OFFSETS_BITS, OFFSETS_MASK, PAGE_FLAGS_AT,
                  PLAYLIST_ENTRIES, PLAYLIST_TREE, ROW_COUNTS_AT, ROWS_PER_GROUP, TABLE_SIZE, TABLES_START,
                  TRACK_STRINGS_AT, TRACKS, data_pages, slots, table_at, text)

GENRES, ARTISTS, ALBUMS, LABELS, COLORS, ARTWORK, COLUMNS, CATEGORIES, SORTS, PROPERTIES = \
    1, 2, 3, 4, 6, 13, 16, 17, 18, 19
PAGE_LEN = 4096
FILE_HEAD = struct.Struct("<7I")
TABLE_POINTER = struct.Struct("<4I")
# The fifth field of the file header, the same in every export.
HEAD_FIFTH = 5
FIRST_SEQUENCE = 1
INDEX_FLAGS = 0x64
INDEX_HEAD = struct.Struct("<4H4I2H")
INDEX_HEAD_AT, INDEX_FIRST_AT, INDEX_ENTRIES_AT = 0x20, 0x2C, 0x3C
# An index page ends in this many unused bytes.
INDEX_TAIL = 20
ENTRY_SIZE = 4
NO_PAGE, NO_SLOT, NO_ENTRY = 0x03FFFFFF, 0x1FFF, 0x1FFFFFF8
NEXT_UNUSED_AT, SEQUENCE_AT = 0x0C, 0x14
PAGE_INDEX_AT, NEXT_PAGE_AT, PAGE_SEQUENCE_AT = 0x04, 0x0C, 0x10
FREE_AT, USED_AT, TOUCHED_COUNT_AT, TOUCHED_FIRST_AT = 0x1C, 0x1E, 0x20, 0x22
DATA_PAGE, HAS_ABSENT_ROWS = 0x24, 0x10
OFFSET_SIZE, GROUP_TAIL = 2, 4
ALIGN = 4
# A short string holds its length in seven bits, the terminator included.
SHORT_MAX = 126
LONG_UTF16, LONG_HEAD = 0x90, 4
ENTRY = struct.Struct("<3I")
NODE = struct.Struct("<5I")
NODE_ID_AT, NODE_NAME_AT = 12, 20
TRACK_HEAD = struct.Struct("<HH18I6HBBHH")
TRACK_ROW, TRACK_ID_AT, TRACK_STRINGS = 0x24, 72, 21
# rekordbox leaves this much room after a track's strings, and players expect it.
TRACK_PADDING = 48
ROW_PADDING = 4
# A track, artist or album row carries its slot in the page, in steps of this.
SHIFT_STEP = 0x20
ARTIST, ARTIST_FAR, ALBUM, ALBUM_FAR = 0x60, 0x64, 0x80, 0x84
NAME_FOLLOWS = 0x03
ARTIST_ID_AT, ALBUM_ID_AT = 4, 12
COUNT_AT = 4
PROPERTY_ROW, PROPERTY_PADDING = 0x280, 8
# A property row names where its version and device name start, a byte each.
PROPERTY_OFFSETS = 2
# What a category or sort row holds when the players do not show it.
HIDDEN = 1
# The one row of exportExt.pdb's eighth table; only the id in it is understood.
TAG_OWNER_ROW, TAG_OWNER_STRINGS, TAG_OWNER_PADDING = 0x700, 5, 20
ON, OFF = "ON", "OFF"
DATE = "%Y-%m-%d"
DATE_LENGTH = len("YYYY-MM-DD")
# What rekordbox writes for a field Modulr has no value for.
UNKNOWN_3 = "2"
ISRC, FIELD_3, KUVO, AUTOLOAD, ADDED, RELEASED, ANALYSIS, ANALYSED, COMMENT, TITLE, FILE, PATH = \
    0, 3, 6, 7, 10, 11, 14, 15, 16, 17, 19, 20


class NoRoom(Exception):
    """The file cannot take another page; the message says why."""


def align(size):
    return -(-size // ALIGN) * ALIGN


def string(value):
    """A DeviceSQL string: short ASCII when it fits, UTF-16 otherwise."""
    value = value or ""
    if value.isascii() and len(value) < SHORT_MAX:
        return bytes([(len(value) + 1) << 1 | 1]) + value.encode("ascii")
    raw = value.encode("utf-16-le")
    return struct.pack("<BHB", LONG_UTF16, len(raw) + LONG_HEAD, 0) + raw


def is_short(value):
    return string(value)[0] != LONG_UTF16


class Page:
    def __init__(self, data, start, page_len):
        self.data, self.start, self.page_len = data, start, page_len
        self.touched = set()

    def u16(self, at):
        return struct.unpack_from("<H", self.data, self.start + at)[0]

    def put16(self, at, value):
        struct.pack_into("<H", self.data, self.start + at, value)

    @property
    def counts(self):
        packed = int.from_bytes(self.data[self.start + ROW_COUNTS_AT:self.start + ROW_COUNTS_AT + 3], "little")
        return packed & OFFSETS_MASK, packed >> OFFSETS_BITS

    def set_counts(self, offsets, present):
        self.data[self.start + ROW_COUNTS_AT:self.start + ROW_COUNTS_AT + 3] = \
            (offsets | present << OFFSETS_BITS).to_bytes(3, "little")

    def group(self, slot):
        return self.start + self.page_len - slot // ROWS_PER_GROUP * GROUP_SIZE, slot % ROWS_PER_GROUP

    def present(self, slot):
        base, bit = self.group(slot)
        return bool(struct.unpack_from("<H", self.data, base - 4)[0] >> bit & 1)

    def row(self, slot):
        base, bit = self.group(slot)
        return self.start + HEAP_START + struct.unpack_from("<H", self.data, base - 6 - 2 * bit)[0]

    def mark(self, slot, present):
        base, bit = self.group(slot)
        flags = struct.unpack_from("<H", self.data, base - 4)[0]
        struct.pack_into("<H", self.data, base - 4, flags | 1 << bit if present else flags & ~(1 << bit))
        offsets, count = self.counts
        self.set_counts(offsets, count + (1 if present else -1))
        self.touched.add(slot)

    def remove(self, slot):
        self.mark(slot, False)
        self.data[self.start + PAGE_FLAGS_AT] |= HAS_ABSENT_ROWS

    def room_for(self, size):
        offsets, _ = self.counts
        tail = OFFSET_SIZE + (GROUP_TAIL if offsets % ROWS_PER_GROUP == 0 else 0)
        return self.u16(FREE_AT) >= align(size) + tail

    def next_slot(self):
        return self.counts[0]

    def append(self, row):
        offsets, count = self.counts
        size = align(len(row))
        used = self.u16(USED_AT)
        at = self.start + HEAP_START + used
        self.data[at:at + size] = row.ljust(size, b"\0")
        base, bit = self.group(offsets)
        if bit == 0:
            struct.pack_into("<HH", self.data, base - 4, 0, 0)
        struct.pack_into("<H", self.data, base - 6 - 2 * bit, used)
        self.put16(USED_AT, used + size)
        self.put16(FREE_AT, self.u16(FREE_AT) - size - OFFSET_SIZE - (GROUP_TAIL if bit == 0 else 0))
        self.set_counts(offsets + 1, count)
        self.mark(offsets, True)
        return at

    def seal(self, sequence):
        """Records the edit as rekordbox does: the page takes the file's
        sequence and names the rows touched, overall and group by group."""
        offsets, _ = self.counts
        for first in range(0, offsets, ROWS_PER_GROUP):
            base, _ = self.group(first)
            mask = sum(1 << slot - first for slot in self.touched if first <= slot < first + ROWS_PER_GROUP)
            struct.pack_into("<H", self.data, base - 2, mask)
        struct.pack_into("<I", self.data, self.start + PAGE_SEQUENCE_AT, sequence)
        self.put16(TOUCHED_COUNT_AT, len(self.touched))
        self.put16(TOUCHED_FIRST_AT, min(self.touched))


class Pdb:
    def __init__(self, data):
        self.data = bytearray(data)
        self.page_len = struct.unpack_from("<I", self.data, 4)[0]
        self.opened = {}

    def page(self, start):
        if start not in self.opened:
            self.opened[start] = Page(self.data, start, self.page_len)
        return self.opened[start]

    def pages(self, table):
        return [self.page(start) for start in data_pages(self.data, table)]

    def rows(self, table):
        """(page, slot, where the row starts) for every present row."""
        for page in self.pages(table):
            for slot, _, _ in slots(self.data, page.start):
                if page.present(slot):
                    yield page, slot, page.row(slot)

    def grow(self, table):
        """Adds the table's spare page to its chain and names a new spare past the file's end."""
        at = table_at(self.data, table)
        _, spare, first, last = struct.unpack_from("<4I", self.data, at)
        start = spare * self.page_len
        if len(self.data) < start + self.page_len:
            self.data.extend(bytes(start + self.page_len - len(self.data)))
        elif self.data[start + PAGE_FLAGS_AT]:
            raise NoRoom("the spare page of a table in export.pdb is in use")
        following = struct.unpack_from("<I", self.data, NEXT_UNUSED_AT)[0]
        self.data[start:start + self.page_len] = bytes(self.page_len)
        struct.pack_into("<3I", self.data, start + PAGE_INDEX_AT, spare, table, following)
        self.data[start + PAGE_FLAGS_AT] = DATA_PAGE
        struct.pack_into("<H", self.data, start + FREE_AT, self.page_len - HEAP_START)
        struct.pack_into("<I", self.data, last * self.page_len + NEXT_PAGE_AT, spare)
        if self.data[last * self.page_len + PAGE_FLAGS_AT] & INDEX_PAGE:
            struct.pack_into("<I", self.data, last * self.page_len + INDEX_FIRST_AT, spare)
        struct.pack_into("<4I", self.data, at, table, following, first, spare)
        struct.pack_into("<I", self.data, NEXT_UNUSED_AT, following + 1)
        self.opened.pop(start, None)
        return self.page(start)

    def add(self, table, build):
        """Appends the row `build(slot)` returns to the first page with room, a new page if none has."""
        pages = self.pages(table)
        for page in reversed(pages):
            if page.room_for(len(build(page.next_slot()))):
                return page.append(build(page.next_slot()))
        page = self.grow(table)
        return page.append(build(page.next_slot()))

    def sealed(self):
        sequence = struct.unpack_from("<I", self.data, SEQUENCE_AT)[0]
        for start in sorted(self.opened):
            if self.opened[start].touched:
                self.opened[start].seal(sequence)
                sequence += 1
        struct.pack_into("<I", self.data, SEQUENCE_AT, sequence)
        return bytes(self.data)


def padded(row, padding=ROW_PADDING):
    return row.ljust(align(len(row)) + padding, b"\0")


def named_row(name, *ids):
    return lambda slot: struct.pack(f"<{len(ids)}I", *ids) + string(name)


def artist_row(name, ident):
    def build(slot):
        shift = slot * SHIFT_STEP & 0xFFFF
        if is_short(name):
            return padded(struct.pack("<HHIBB", ARTIST, shift, ident, NAME_FOLLOWS, 10) + string(name))
        return padded(struct.pack("<HHIBBH", ARTIST_FAR, shift, ident, NAME_FOLLOWS, 12, 12) + string(name))
    return build


def album_row(album, ident):
    artist, name = album
    def build(slot):
        shift = slot * SHIFT_STEP & 0xFFFF
        if is_short(name):
            return padded(struct.pack("<HHIIIIBB", ALBUM, shift, 0, artist, ident, 0, NAME_FOLLOWS, 22) + string(name))
        return padded(struct.pack("<HHIIIIBBH", ALBUM_FAR, shift, 0, artist, ident, 0, NAME_FOLLOWS, 24, 24)
                      + string(name))
    return build


def day(value):
    return value.strftime(DATE) if hasattr(value, "strftime") else str(value or "")[:DATE_LENGTH]


def track_row(content):
    """A track row from a row of the library's content table."""
    def number(name, limit=0xFFFFFFFF):
        return min(int(getattr(content, name, None) or 0), limit)

    strings = [""] * TRACK_STRINGS
    strings[ISRC], strings[FIELD_3] = content.isrc or "", UNKNOWN_3
    strings[KUVO] = ON if content.isKuvoDeliverStatusOn else OFF
    strings[AUTOLOAD] = ON if content.isHotCueAutoLoadOn else OFF
    strings[ADDED] = strings[ANALYSED] = day(content.dateAdded)
    strings[RELEASED] = day(content.releaseDate)
    strings[ANALYSIS], strings[COMMENT] = content.analysisDataFilePath or "", content.djComment or ""
    strings[TITLE], strings[FILE], strings[PATH] = content.title or "", content.fileName or "", content.path or ""

    def build(slot):
        head = TRACK_HEAD.pack(
            TRACK_ROW, slot * SHIFT_STEP & 0xFFFF, number("contentLink"), number("samplingRate"),
            number("artist_id_composer"), number("fileSize"), number("masterContentId"), number("masterDbId"),
            number("image_id"), number("key_id"), number("artist_id_originalArtist"), number("label_id"),
            number("artist_id_remixer"), number("bitrate"), number("trackNo"), number("bpmx100"), number("genre_id"),
            number("album_id"), number("artist_id_artist"), content.content_id, number("discNo", 0xFFFF),
            number("djPlayCount", 0xFFFF), number("releaseYear", 0xFFFF), number("bitDepth", 0xFFFF),
            number("length", 0xFFFF), number("analysedBits", 0xFFFF), number("color_id", 0xFF),
            number("rating", 0xFF), number("fileType", 0xFFFF), 3)
        body, offsets = b"", []
        start = TRACK_STRINGS_AT + TRACK_STRINGS * OFFSET_SIZE
        for value in strings:
            if not is_short(value):
                body = body.ljust(align(start + len(body)) - start, b"\0")
            offsets.append(start + len(body))
            body += string(value)
        return padded(head + struct.pack(f"<{TRACK_STRINGS}H", *offsets) + body, TRACK_PADDING)
    return build


def node_row(node):
    return lambda slot: NODE.pack(node["parent"], 0, node["order"], node["id"], 1 if node["folder"] else 0) \
        + string(node["name"])


def color_row(ident, name):
    return lambda slot: struct.pack("<IBHB", 0, ident, ident, 0) + string(name)


def column_row(ident, kind, name):
    return lambda slot: struct.pack("<HH", ident, kind) + string(name)


def category_row(ident, menu, place, state, info):
    return lambda slot: struct.pack("<HHBBH", menu, ident, info, state, place)


def sort_row(ident, menu, place):
    return lambda slot: struct.pack("<HHBBH", menu, ident, 0 if place else HIDDEN, place, 0)


def property_row(name, version, created):
    def build(slot):
        fixed = struct.pack("<HHII", PROPERTY_ROW, slot * SHIFT_STEP & 0xFFFF, 0, 0)
        date, edition = string(created), string(version)
        edition_at = len(fixed) + len(date) + PROPERTY_OFFSETS
        return padded(fixed + date + bytes([edition_at, edition_at + len(edition)]) + edition + string(name),
                      PROPERTY_PADDING)
    return build


def tag_owner_row(owner):
    def build(slot):
        fixed = struct.pack("<HH5II", TAG_OWNER_ROW, slot * SHIFT_STEP & 0xFFFF, 0, 0, 0, 0, 0, owner) + string("")
        first = len(fixed) + TAG_OWNER_STRINGS
        return padded(fixed + bytes(range(first, first + TAG_OWNER_STRINGS)) + string("") * TAG_OWNER_STRINGS,
                      TAG_OWNER_PADDING)
    return build


def index_page(index, table, spare):
    page = bytearray(PAGE_LEN)
    struct.pack_into("<4I", page, PAGE_INDEX_AT, index, table, spare, FIRST_SEQUENCE)
    page[PAGE_FLAGS_AT] = INDEX_FLAGS
    entries = (PAGE_LEN - INDEX_TAIL - INDEX_ENTRIES_AT) // ENTRY_SIZE
    INDEX_HEAD.pack_into(page, INDEX_HEAD_AT, NO_SLOT, NO_SLOT, entries, 0, index, NO_PAGE, NO_PAGE, 0, 0, NO_SLOT)
    struct.pack_into(f"<{entries}I", page, INDEX_ENTRIES_AT, *[NO_ENTRY] * entries)
    return page


def new_file(tables, seeded):
    """A file of empty tables as rekordbox lays a new drive out, each an index
    page and a spare. `seeded` is [(table, [row builders])], written a table at
    a time in the order given, which is the order the pages are numbered in."""
    pages = [bytearray(PAGE_LEN)]
    for number, table in enumerate(tables):
        index = len(pages)
        TABLE_POINTER.pack_into(pages[0], TABLES_START + number * TABLE_SIZE, table, index + 1, index, index)
        pages += [index_page(index, table, index + 1), bytearray(PAGE_LEN)]
    FILE_HEAD.pack_into(pages[0], 0, 0, PAGE_LEN, len(tables), len(pages), HEAD_FIFTH, FIRST_SEQUENCE, 0)
    data = b"".join(pages)
    for table, rows in seeded:
        pdb = Pdb(data)
        for build in rows:
            pdb.add(table, build)
        data = pdb.sealed()
    # The file stops one page short of the last spare named.
    return data.ljust((struct.unpack_from("<I", data, NEXT_UNUSED_AT)[0] - 1) * PAGE_LEN, b"\0")


def fill(pdb, table, id_at, wanted, build):
    """Adds the rows of a lookup table the file lacks; wanted is {id: what build takes ahead of the id}."""
    held = {struct.unpack_from("<I", pdb.data, row + id_at)[0] for _, _, row in pdb.rows(table)}
    for ident in sorted(set(wanted) - held):
        pdb.add(table, build(wanted[ident], ident))


def mirror_tracks(pdb, contents):
    wanted = {c.content_id: c for c in contents}
    held, added, dropped = set(), [], 0
    for page, slot, row in list(pdb.rows(TRACKS)):
        ident = struct.unpack_from("<I", pdb.data, row + TRACK_ID_AT)[0]
        content = wanted.get(ident)
        if content is None or ident in held:
            page.remove(slot)
            dropped += 1
            continue
        offsets = struct.unpack_from(f"<{TRACK_STRINGS}H", pdb.data, row + TRACK_STRINGS_AT)
        at = row + offsets[ANALYSIS]
        path = content.analysisDataFilePath or ""
        moved = text(pdb.data, at) != path
        encoded = string(path)
        # Only overwrite a short string of exactly the same size. Other layouts need new offsets.
        fits = encoded[0] & 1 and pdb.data[at] == encoded[0]
        if text(pdb.data, row + offsets[TITLE]) != (content.title or "") or (moved and not fits):
            page.remove(slot)
            added.append(content)
            continue
        if moved:
            pdb.data[at:at + len(encoded)] = encoded
            page.touched.add(slot)
        held.add(ident)
        old = TRACK_HEAD.unpack_from(pdb.data, row)
        new = TRACK_HEAD.unpack_from(track_row(content)(slot))
        if old[2:] != new[2:]:
            TRACK_HEAD.pack_into(pdb.data, row, *old[:2], *new[2:])
            page.touched.add(slot)
    fresh = [c for c in contents if c.content_id not in held and c not in added]
    for content in sorted(added + fresh, key=lambda c: c.content_id):
        pdb.add(TRACKS, track_row(content))
    if fresh or dropped:
        for page, slot, row in pdb.rows(PROPERTIES):
            struct.pack_into("<I", pdb.data, row + COUNT_AT, len(held) + len(added) + len(fresh))
            page.touched.add(slot)
    return held | {c.content_id for c in added + fresh}, len(fresh)


def mirror_tree(pdb, nodes):
    wanted = {node["id"]: node for node in nodes}
    seen, removed = set(), 0
    for page, slot, row in list(pdb.rows(PLAYLIST_TREE)):
        parent, _, order, ident, folder = NODE.unpack_from(pdb.data, row)
        node = wanted.get(ident)
        if node is None or ident in seen or text(pdb.data, row + NODE_NAME_AT) != node["name"] \
                or bool(folder) != node["folder"]:
            page.remove(slot)
            removed += 1
            continue
        seen.add(ident)
        if (parent, order) != (node["parent"], node["order"]):
            struct.pack_into("<I", pdb.data, row, node["parent"])
            struct.pack_into("<I", pdb.data, row + 8, node["order"])
            page.touched.add(slot)
    for ident in sorted(set(wanted) - seen):
        pdb.add(PLAYLIST_TREE, node_row(wanted[ident]))
    return removed


def mirror_entries(pdb, nodes, tracks):
    wanted = {(position, track, node["id"])
              for node in nodes if not node["folder"]
              for position, track in enumerate((t for t in node["tracks"] if t in tracks), start=1)}
    spare = []
    for page in pdb.pages(PLAYLIST_ENTRIES):
        for slot, _, _ in slots(pdb.data, page.start):
            entry = ENTRY.unpack_from(pdb.data, page.row(slot))
            if page.present(slot) and entry in wanted:
                wanted.discard(entry)
            else:
                spare.append((page, slot))
    # Rows no longer wanted are written over first, then the slots rekordbox emptied earlier.
    spare.sort(key=lambda found: not found[0].present(found[1]))
    for entry in sorted(wanted, key=lambda e: (e[2], e[0])):
        if not spare:
            pdb.add(PLAYLIST_ENTRIES, lambda slot, entry=entry: ENTRY.pack(*entry))
            continue
        page, slot = spare.pop(0)
        ENTRY.pack_into(pdb.data, page.row(slot), *entry)
        if page.present(slot):
            page.touched.add(slot)
        else:
            page.mark(slot, True)
    for page, slot in spare:
        if page.present(slot):
            page.remove(slot)


def mirror(data, library):
    """export.pdb's bytes with the library's tracks, playlists and folders in
    it. `library` is what `snapshot` returns."""
    pdb = Pdb(data)
    fill(pdb, GENRES, 0, library["genres"], named_row)
    fill(pdb, LABELS, 0, library["labels"], named_row)
    fill(pdb, KEYS, 0, library["keys"], lambda name, ident: named_row(name, ident, ident))
    fill(pdb, ARTWORK, 0, library["images"], named_row)
    fill(pdb, ARTISTS, ARTIST_ID_AT, library["artists"], artist_row)
    fill(pdb, ALBUMS, ALBUM_ID_AT, library["albums"], album_row)
    tracks, added = mirror_tracks(pdb, library["contents"])
    removed = mirror_tree(pdb, library["nodes"])
    mirror_entries(pdb, library["nodes"], tracks)
    return pdb.sealed(), {"tracks": added, "removed": removed}


def snapshot(db, models, nodes):
    """What `mirror` needs from an open exportLibrary.db; nodes are the playlists as usb.read_library gives them."""
    def names(model, key, value="name"):
        return {getattr(row, key): getattr(row, value) or "" for row in db.query(model)}

    return {"contents": list(db.query(models.Content)), "nodes": nodes,
            "genres": names(models.Genre, "genre_id"), "labels": names(models.Label, "label_id"),
            "keys": names(models.Key, "key_id"), "images": names(models.Image, "image_id", "path"),
            "artists": names(models.Artist, "artist_id"),
            "albums": {a.album_id: (a.artist_id or 0, a.name or "") for a in db.query(models.Album)}}
