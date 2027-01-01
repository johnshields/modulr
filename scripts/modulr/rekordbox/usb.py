"""Read-only view of a rekordbox USB export, as a CDJ reads it: the drive's
playlists and folders with each track's BPM and key (REKORDBOX_USB line),
then the tracks' cues and beat grids (REKORDBOX_USB_CUES line), both for
RekordboxUsb.swift. exportLibrary.db is read when the drive has one, as that
is the library Modulr's export writes; export.pdb otherwise. The layout of
export.pdb follows Deep Symmetry's crate-digger analysis.
"""
import os
import struct

from ..logger import emit
from .anlz import BEAT_SIZE, GRID_TAG, contents, entries, tags
from .cues import HOT_KINDS, MEMORY
from .reader import PALETTE_SIZE, PLAYLIST_ATTRIBUTE, grid_runs

MARKER = "REKORDBOX_USB: "
CUES_MARKER = "REKORDBOX_USB_CUES: "
# FAT32 and exFAT drives, then HFS+ ones.
PDB_PATHS = ("PIONEER/rekordbox/export.pdb", ".PIONEER/rekordbox/export.pdb")
LIBRARY_PATHS = ("PIONEER/rekordbox/exportLibrary.db", ".PIONEER/rekordbox/exportLibrary.db")

TRACKS, KEYS, PLAYLIST_TREE, PLAYLIST_ENTRIES = 0, 5, 7, 8
TABLES_START = 0x1C
TABLE_SIZE = 16
HEAP_START = 0x28
ROW_COUNTS_AT = 0x18
PAGE_FLAGS_AT = 0x1B
# A page with this flag holds an index, not rows.
INDEX_PAGE = 0x40
ROWS_PER_GROUP = 16
# The low bits of a page's packed counts are the slots handed out; the rest is the rows present.
OFFSETS_MASK, OFFSETS_BITS = 0x1FFF, 13
GROUP_SIZE = 0x24
LONG_ASCII, LONG_UTF16 = 0x40, 0x90
TRACK_STRINGS_AT = 0x5E
ANALYZE_PATH, FILE_PATH = 14, 20
ROOT = 0

LOOP = 2
NO_TIME = 0xFFFFFFFF


class Unreadable(Exception):
    """The drive holds no export that can be read; the message says why."""


def first_on(drive, paths):
    return next((p for p in (os.path.join(drive, rel) for rel in paths) if os.path.exists(p)), None)


def pdb_path(drive):
    return first_on(drive, PDB_PATHS)


def library_path(drive):
    return first_on(drive, LIBRARY_PATHS)


def text(data, pos):
    """A DeviceSQL string: short ASCII, long ASCII or long UTF-16."""
    kind = data[pos]
    if kind in (LONG_ASCII, LONG_UTF16):
        length = struct.unpack_from("<H", data, pos + 1)[0]
        raw = data[pos + 4:pos + length]
        return raw.decode("utf-16-le" if kind == LONG_UTF16 else "ascii", "replace")
    if kind & 1:
        return data[pos + 1:pos + (kind >> 1)].decode("ascii", "replace")
    return ""


def table_at(data, table):
    """Where a table's pointer sits in the file header, or None."""
    for index in range(struct.unpack_from("<I", data, 8)[0]):
        at = TABLES_START + index * TABLE_SIZE
        if struct.unpack_from("<I", data, at)[0] == table:
            return at
    return None


def data_pages(data, table):
    """Where each page of rows starts, following the table's chain of pages."""
    at = table_at(data, table)
    if at is None:
        return
    page_len = struct.unpack_from("<I", data, 4)[0]
    _, _, first, last = struct.unpack_from("<4I", data, at)
    seen = set()
    page = first
    while page not in seen and (page + 1) * page_len <= len(data):
        seen.add(page)
        start = page * page_len
        kind, following = struct.unpack_from("<II", data, start + 8)
        if kind != table:
            return
        if not data[start + PAGE_FLAGS_AT] & INDEX_PAGE:
            yield start
        if page == last:
            return
        page = following


def slots(data, start):
    """(slot, group base, bit) for every row slot a page has handed out."""
    page_len = struct.unpack_from("<I", data, 4)[0]
    offsets = int.from_bytes(data[start + ROW_COUNTS_AT:start + ROW_COUNTS_AT + 3], "little") & OFFSETS_MASK
    for slot in range(offsets):
        yield slot, start + page_len - slot // ROWS_PER_GROUP * GROUP_SIZE, slot % ROWS_PER_GROUP


def rows(data, table):
    """Where each present row of a table starts, following its chain of pages."""
    for start in data_pages(data, table):
        for _, base, bit in slots(data, start):
            if struct.unpack_from("<H", data, base - 4)[0] >> bit & 1:
                yield start + HEAP_START + struct.unpack_from("<H", data, base - 6 - 2 * bit)[0]


def parse(data):
    """The export's tracks by id and its playlist tree:
    ({id: {"path", "anlz", "bpm", "key"}}, [{"id", "parent", "order", "folder", "name", "tracks"}])."""
    keys = {struct.unpack_from("<I", data, row)[0]: text(data, row + 8) for row in rows(data, KEYS)}
    tracks = {}
    for row in rows(data, TRACKS):
        key_id, tempo, track_id = (struct.unpack_from("<I", data, row + at)[0] for at in (32, 56, 72))
        strings = struct.unpack_from("<21H", data, row + TRACK_STRINGS_AT)
        tracks[track_id] = {"path": text(data, row + strings[FILE_PATH]),
                            "anlz": text(data, row + strings[ANALYZE_PATH]),
                            "bpm": tempo / 100 if tempo else None, "key": keys.get(key_id) or None}
    entries = {}
    for row in rows(data, PLAYLIST_ENTRIES):
        position, track_id, playlist_id = struct.unpack_from("<3I", data, row)
        entries.setdefault(playlist_id, []).append((position, track_id))
    nodes = []
    for row in rows(data, PLAYLIST_TREE):
        parent, _, order, node_id, folder = struct.unpack_from("<5I", data, row)
        nodes.append({"id": node_id, "parent": parent, "order": order, "folder": folder != 0,
                      "name": text(data, row + 20),
                      "tracks": [track for _, track in sorted(entries.get(node_id, []))]})
    return tracks, nodes


def on_drive(drive, path):
    return os.path.join(drive, path.lstrip("/")) if path else ""


def playlist_rows(drive, tracks, nodes):
    """Playlists and folders in the order a CDJ lists them, each folder ahead of
    what it holds: [{"id", "parent", "name", "folder", "paths"}]. A top-level row has no parent."""
    children = {}
    for node in sorted(nodes, key=lambda n: n["order"]):
        children.setdefault(node["parent"], []).append(node)
    out = []

    def walk(parent, seen):
        for node in children.get(parent, []):
            if node["id"] in seen:
                continue
            paths = [on_drive(drive, tracks[t]["path"]) for t in node["tracks"] if t in tracks and tracks[t]["path"]]
            out.append({"id": str(node["id"]), "parent": str(parent) if parent != ROOT else "",
                        "name": node["name"], "folder": node["folder"], "paths": paths})
            walk(node["id"], seen | {node["id"]})

    walk(ROOT, {ROOT})
    return out


def track_rows(drive, tracks):
    """Playlist display fields available before reading audio files."""
    out = []
    for track in tracks.values():
        row = {k: track[k] for k in ("bpm", "key", "artist", "genre", "duration", "bitrate") if track.get(k)}
        if row and track["path"]:
            out.append({"path": on_drive(drive, track["path"]), **row})
    return out


def mark(pad, loop, ms, end, color=0):
    """One cue of an analysis file as Modulr holds it, or None when it cannot be used."""
    if ms == NO_TIME or pad > len(HOT_KINDS):
        return None
    out = {"ms": ms, "kind": HOT_KINDS[pad - 1] if pad else MEMORY}
    if loop:
        if end != NO_TIME and end > ms:
            out["end"] = end
        elif pad:
            return None
    if pad and 1 <= color <= PALETTE_SIZE:
        out["color"] = color
    return out


def old_cue(data, pos):
    pad, = struct.unpack_from(">I", data, pos + 12)
    ms, end = struct.unpack_from(">II", data, pos + 32)
    return mark(pad, data[pos + 28] == LOOP, ms, end)


def new_cue(data, pos):
    pad, = struct.unpack_from(">I", data, pos + 12)
    ms, end = struct.unpack_from(">II", data, pos + 20)
    comment, = struct.unpack_from(">I", data, pos + 40)
    color_at = pos + 44 + comment
    return mark(pad, data[pos + 16] == LOOP, ms, end, data[color_at] if color_at < len(data) else 0)


# Each cue list tag with its entries' marker and reader, the newer list first.
CUE_LISTS = ((b"PCO2", b"PCP2", new_cue), (b"PCOB", b"PCPT", old_cue))


def marks(data):
    """Cues in time order from the newer cue list when it holds any, else the older one."""
    for tag, magic, read in CUE_LISTS:
        found = {}
        for kind, start, header, end in tags(data):
            if kind != tag:
                continue
            for pos in entries(data, start + header, end, magic):
                cue = read(data, pos)
                if cue:
                    found[(cue["kind"], cue["ms"])] = cue
        if found:
            return sorted(found.values(), key=lambda m: (m["ms"], m["kind"]))
    return []


def grid(data):
    """The beat grid tag as runs of one tempo."""
    for kind, start, header, end in tags(data):
        if kind != GRID_TAG:
            continue
        count = min(struct.unpack_from(">I", data, start + 20)[0], (end - start - header) // BEAT_SIZE)
        beats = [struct.unpack_from(">HHI", data, start + header + i * BEAT_SIZE) for i in range(count)]
        return grid_runs([ms / 1000 for _, _, ms in beats], [tempo / 100 for _, tempo, _ in beats],
                         [beat for beat, _, _ in beats])
    return []


def analysis(dat_path):
    """(cues, beat grid) of one track. The grid is the .DAT file's; the cues
    are the .EXT file's when there is one, as its list carries their colors."""
    dat = contents(dat_path)
    ext = contents(dat_path[:-3] + "EXT")
    try:
        return marks(ext or dat), grid(dat)
    except (struct.error, IndexError):  # a damaged analysis file only costs that track its cues and grid
        return [], []


def cue_rows(drive, tracks):
    """[{"path", "marks", "grid"}] for the tracks with cues or a beat grid."""
    out = []
    for track in tracks.values():
        if not track["path"] or not track["anlz"]:
            continue
        cues, beats = analysis(on_drive(drive, track["anlz"]))
        if cues or beats:
            out.append({"path": on_drive(drive, track["path"]), "marks": cues, "grid": beats})
    return out


def library_rows(db, models, display=False):
    """An open exportLibrary.db in the shape parse gives."""
    keys = {key.key_id: key.name for key in db.query(models.Key)}
    if display:
        artists = {a.artist_id: a.name for a in db.query(models.Artist)}
        genres = {g.genre_id: g.name for g in db.query(models.Genre)}
    tracks = {}
    for c in db.query(models.Content):
        row = {"path": c.path, "anlz": c.analysisDataFilePath,
               "bpm": c.bpmx100 / 100 if c.bpmx100 else None, "key": keys.get(c.key_id) or None}
        if display:
            row.update(artist=artists.get(c.artist_id_artist), genre=genres.get(c.genre_id),
                       duration=c.length, bitrate=c.bitrate)
        tracks[c.content_id] = row
    held = {}
    for row in db.query(models.PlaylistContent).order_by(models.PlaylistContent.sequenceNo):
        held.setdefault(row.playlist_id, []).append(row.content_id)
    nodes = [{"id": p.playlist_id, "parent": p.playlist_id_parent, "order": p.sequenceNo,
              "folder": p.attribute != PLAYLIST_ATTRIBUTE, "name": p.name, "tracks": held.get(p.playlist_id, [])}
             for p in db.query(models.Playlist)]
    return tracks, nodes


def read_library(path, unlock=True, display=False):
    """exportLibrary.db in the shape parse gives, or None when it cannot be read."""
    try:
        from pyrekordbox.onelibrary import OneLibrary, models
        from sqlalchemy.exc import SQLAlchemyError
    except ImportError:
        return None
    try:
        db = OneLibrary(path, unlock=unlock)
    except (SQLAlchemyError, OSError):
        return None
    try:
        return library_rows(db, models, display=display)
    except SQLAlchemyError:
        return None
    finally:
        db.close()


def read_export(drive, unlock=True, display=False):
    library = library_path(drive)
    found = read_library(library, unlock, display=display) if library else None
    if found:
        return found
    path = pdb_path(drive)
    if path is None:
        raise Unreadable("no rekordbox export on this drive")
    try:
        with open(path, "rb") as f:
            return parse(f.read())
    except (OSError, struct.error, IndexError) as exc:
        raise Unreadable(f"could not read the rekordbox export: {exc}")


def print_drive(drive):
    try:
        tracks, nodes = read_export(drive, display=True)
    except Unreadable as exc:
        emit(MARKER, {"playlists": [], "tracks": [], "error": str(exc)})
        return
    paths = [on_drive(drive, track["path"]) for track in tracks.values() if track["path"]]
    emit(MARKER, {"playlists": playlist_rows(drive, tracks, nodes), "tracks": track_rows(drive, tracks),
                  "paths": paths})
    emit(CUES_MARKER, {"tracks": cue_rows(drive, tracks)})
