"""Writes Modulr playlists into a rekordbox USB: into exportLibrary.db, then
into export.pdb so both of the drive's libraries hold the same.

Both are backed up first. Nothing on the drive is removed except stray
copies of a playlist.
"""
import datetime
import filecmp
import os
import re
import shutil
import struct
import subprocess
import zlib

from ..logger import emit, load_request
from ..mastering.ffmpeg import FfmpegRunner
from ..metadata.files import slug
from ..metadata.naming import readable_title
from .anlz import ANLZ_MAGIC, GRID_TAG, contents, tag, tags
from .backup import USB_BACKUP_DIR as BACKUP_DIR
from .backup import backup
from .cues import HOT_KINDS, MEMORY
from .grids import grid_tag, replace
from .reader import DEFAULT_DB, PLAYLIST_ATTRIBUTE, SHARE_DIR, SIDECARS, Unavailable, fold, open_copy
from .relocate import file_type
from . import devicesql
from .blank import Unprepared, setup
from .usb import LOOP, NO_TIME, analysis, library_path, library_rows, on_drive, pdb_path, read_library
from .writer import FOLDER, FOLDER_ATTRIBUTE, PLAYLIST, rekordbox_running

MARKER = "REKORDBOX_EXPORT: "
PROGRESS_MARKER = "REKORDBOX_EXPORT_PROGRESS: "
CONTENTS_DIR = "Contents"
ANLZ_DIR = "USBANLZ"
FOLDER_MULTIPLIERS, FOLDER_COUNT, WORD = (0x5BC9, 0x93B5), 200003, 0xFFFFFFFF
GROUP_BITS = (0, 2, 6, 7, 9, 13, 16)
UNKNOWN_ARTIST, UNKNOWN_ALBUM = "UnknownArtist", "UnknownAlbum"
# Characters a FAT32 or exFAT name cannot hold.
UNSAFE_NAME = re.compile(r'[\\/:*?"<>|\x00-\x1f]')

TOP_LEVEL = 0
NO_LIBRARY = "This drive has no rekordbox library. Export to it once from rekordbox first."
NO_SETUP = "This drive could not be set up for rekordbox."
NO_PYREKORDBOX = "pyrekordbox is not installed; run scripts/setup.sh"
ANLZ_HEADER = struct.pack(">IIII", 1, 0x10000, 0x10000, 0)
ANLZ_HEADER_SIZE = 28
PATH_TAG, CUES_TAG, CUES2_TAG = b"PPTH", b"PCOB", b"PCO2"
CUE_ENTRY, CUE2_ENTRY = b"PCPT", b"PCP2"
HOT_LIST, MEMORY_LIST = 1, 0
PLAIN_CUE = 1
NO_NEIGHBOUR = 0xFFFF
CUE_ENTRY_HEADER, CUE_ENTRY_SIZE = 28, 56
CUE2_ENTRY_HEADER, CUE2_ENTRY_SIZE = 16, 88
TIME_SCALE = 1000
CARRIED = ("DAT", "EXT", "2EX")
# rekordbox's empty vocal detection tag for older analysis without confidence data.
EMPTY_PVDI = tag(b"PVDI", struct.pack(">III", 0x400, 0x56220001, 0))
# analysedBits as rekordbox writes it for a track with and without the three-band waveform file.
ANALYSED_PLAIN, ANALYSED_FULL = 41, 105
MASTER_ID, ARTWORK = "id", "artwork"
LIBRARY_ID, TAGS_ID = "library", "tags"
ID_QUERIES = {LIBRARY_ID: "SELECT DBID FROM djmdProperty",
              TAGS_ID: "SELECT ID FROM djmdCloudProperty WHERE Reserved1 = 'SyncService'"}
# contentLink as rekordbox sets it on a track it exports.
CONTENT_LINK = 0xD0700
ARTWORK_DIR, ARTWORK_PREFIX, ARTWORK_PER_FOLDER = "Artwork", "c", 20
# rekordbox keeps each cover in three sizes; the device takes the small and medium ones.
ARTWORK_SMALL, ARTWORK_MEDIUM = "_s", "_m"
DEFAULT_BIT_DEPTH = 16
# rekordbox's own list on a device, kept under the exported playlists.
LAST_PLAYLIST = "CUE Analysis Playlist"
# rekordbox numbers the playlists of a drive's folder from zero.
FIRST_SLOT = 0
RUNNING = "Close rekordbox first, so both libraries on the drive can be written."
PDB_BACKUP = ".pdb"
TEMPORARY = ".modulr"
# rekordbox's merge baseline: a copy of exportLibrary.db as the two libraries last agreed.
SYNC_CORE = "exportSyncCore.db"
SYNC_CORE_BACKUP = ".synccore"
# What rekordbox stores in a field that has no value.
BLANKS = {
    "content": {"titleForSearch": "", "artist_id_remixer": 0, "artist_id_originalArtist": 0, "artist_id_composer": 0,
                "album_id": 0, "genre_id": 0, "label_id": 0, "image_id": 0},
    "album": {"artist_id": 0, "image_id": 0, "nameForSearch": ""},
    "artist": {"nameForSearch": ""},
    "playlist": {"image_id": 0},
}


def safe_name(name, fallback):
    cleaned = UNSAFE_NAME.sub("_", (name or "").strip()).strip(". ")
    return cleaned or fallback


def device_path(file_name, artist, album):
    return "/" + "/".join((CONTENTS_DIR, safe_name(artist, UNKNOWN_ARTIST), safe_name(album, UNKNOWN_ALBUM),
                           safe_name(file_name, "track")))


def analysis_folder(path):
    # rekordbox names a track's analysis folder from this hash of its path on the drive.
    number = 0
    for (unit,) in struct.iter_unpack("<H", path.encode("utf-16-le")):
        number = ((number * FOLDER_MULTIPLIERS[0] + unit) & WORD) * FOLDER_MULTIPLIERS[1] + unit & WORD
    return number % FOLDER_COUNT


def analysis_path(pioneer, path, taken):
    number = analysis_folder(path)
    while True:
        group = sum((number >> bit & 1) << place for place, bit in enumerate(GROUP_BITS))
        found = f"/{pioneer}/{ANLZ_DIR}/P{group:03X}/{number:08X}/ANLZ0000.DAT"
        if found not in taken:
            return found
        number += 1


def rehome(drive, old, new):
    source, target = (os.path.dirname(on_drive(drive, path)) for path in (old, new))
    if not os.path.isdir(source):
        return
    os.makedirs(target, exist_ok=True)
    for name in os.listdir(source):
        # On FAT, macOS moves a file's AppleDouble companion along with it.
        held = os.path.join(source, name)
        if os.path.exists(held):
            os.replace(held, os.path.join(target, name))
    os.removedirs(source)


def path_tag(path):
    text = path.encode("utf-16-be") + b"\0\0"
    return tag(PATH_TAG, struct.pack(">I", len(text)), text)


def reconnect_analysis(db, models, drive, pioneer, taken):
    """Recover folder moves left behind by an interrupted export before the library commit."""
    content = models.Content
    for ident, path, old in db.query(content.content_id, content.path, content.analysisDataFilePath).all():
        if not path or not old:
            continue
        target = analysis_path(pioneer, path, set())
        if target in taken or os.path.exists(on_drive(drive, old)):
            continue
        data = contents(on_drive(drive, target))
        if not data.startswith(ANLZ_MAGIC):
            continue
        try:
            embedded = next((data[a:b] for kind, a, _, b in tags(data) if kind == PATH_TAG), None)
        except struct.error:
            continue
        if embedded == path_tag(path):
            db.query(content).filter_by(content_id=ident).update({content.analysisDataFilePath: target})
            taken.add(target)


def pad_of(mark):
    return HOT_KINDS.index(mark["kind"]) + 1 if mark["kind"] in HOT_KINDS else 0


def cue_tag(marks, hot):
    rows = []
    last = len(marks) - 1
    for i, mark in enumerate(marks):
        end = mark.get("end")
        # Memory cues are chained in time order by the index before and after; hot cues are not.
        before = NO_NEIGHBOUR if hot or i == 0 else i - 1
        after = NO_NEIGHBOUR if hot or i == last else i + 1
        rows.append(CUE_ENTRY + struct.pack(
            ">IIIIIHHBBHII16x", CUE_ENTRY_HEADER, CUE_ENTRY_SIZE, pad_of(mark), 0, 0x10000,
            before, after, LOOP if end else PLAIN_CUE, 0, TIME_SCALE, mark["ms"], end or NO_TIME))
    first = -1 if hot or not rows else 0
    return tag(CUES_TAG, struct.pack(">IHHi", HOT_LIST if hot else MEMORY_LIST, 0, len(rows), first), b"".join(rows))


def cue2_tag(marks, hot):
    rows = []
    for mark in marks:
        end = mark.get("end")
        rgb = mark.get("rgb") or 0
        rows.append(CUE2_ENTRY + struct.pack(
            ">IIIBxHIIBB6xHHIBBBB40x", CUE2_ENTRY_HEADER, CUE2_ENTRY_SIZE, pad_of(mark),
            LOOP if end else PLAIN_CUE, TIME_SCALE, mark["ms"], end or NO_TIME, 0, 1, 0, 0, 0,
            mark.get("color") or 0, rgb >> 16 & 0xFF, rgb >> 8 & 0xFF, rgb & 0xFF))
    return tag(CUES2_TAG, struct.pack(">IHH", HOT_LIST if hot else MEMORY_LIST, len(rows), 0), b"".join(rows))


def compose(parts):
    body = b"".join(parts)
    return ANLZ_MAGIC + struct.pack(">II", ANLZ_HEADER_SIZE, ANLZ_HEADER_SIZE + len(body)) + ANLZ_HEADER + body


def carried(data, kinds):
    found = {kind: data[start:end] for kind, start, _, end in tags(data) if kind in kinds}
    return [found[kind] for kind in kinds if kind in found]


def analysis_files(path, marks, runs, source=None):
    """{extension: bytes} of a track's analysis files. `source` holds rekordbox's
    own files for the track by extension; their waveforms are kept, and their
    beat grid when Modulr has none."""
    source = source or {}
    marks = sorted(marks, key=lambda m: (m["ms"], m["kind"]))
    hot = [m for m in marks if m["kind"] in HOT_KINDS]
    memory = [m for m in marks if m["kind"] == MEMORY]
    dat = source.get("DAT", b"")
    ext = source.get("EXT", b"")
    extra = source.get("2EX", b"")
    grid = [grid_tag(runs)] if runs else carried(dat, (GRID_TAG,))
    old = [cue_tag(hot, True), cue_tag(memory, False)]
    new = [cue2_tag(hot, True), cue2_tag(memory, False)]
    prefix = [path_tag(path)]
    out = {
        "DAT": compose(prefix + carried(dat, (b"PVBR",)) + grid + carried(dat, (b"PWAV", b"PWV2")) + old),
        "EXT": compose(prefix + carried(ext, (b"PWV3",)) + old + new
                       + carried(ext, (b"PQT2", b"PWV5", b"PWV4", b"PSSI"))),
    }
    waves = carried(extra, (b"PWV7", b"PWV6", b"PWVC"))
    if waves:
        vocal = carried(extra, (b"PVDI",)) or [EMPTY_PVDI]
        out["2EX"] = compose(prefix + waves + vocal)
    return out


def rekordbox_analysis(paths):
    try:
        with open_copy() as db:
            wanted = {fold(p) for p in paths}
            found = {fold(c.FolderPath): (c.AnalysisDataPath, c.ID, c.ImagePath) for c in db.get_content()
                     if c.FolderPath and fold(c.FolderPath) in wanted and c.AnalysisDataPath}
    except Exception:  # no rekordbox on this Mac only costs the export its waveforms
        return {}
    share = os.path.join(os.path.dirname(DEFAULT_DB), SHARE_DIR)
    out = {}
    for key, (relative, master_id, image) in found.items():
        base = os.path.join(share, relative.lstrip("/"))[:-3]
        files = {ext: contents(base + ext) for ext in CARRIED}
        if files["DAT"]:
            files[MASTER_ID] = int(master_id)
            files[ARTWORK] = os.path.join(share, image.lstrip("/")) if image else None
            out[key] = files
    return out


def rekordbox_ids():
    """The ids rekordbox keeps for its library and its My Tags, which a drive made for it carries."""
    from sqlalchemy import text
    from sqlalchemy.exc import SQLAlchemyError
    try:
        with open_copy() as db:
            return {name: int(db.session.execute(text(query)).scalar() or 0) for name, query in ID_QUERIES.items()}
    except (Unavailable, SQLAlchemyError, OSError, ValueError):
        return {}


def put_artwork(db, drive, pioneer, content, artwork):
    from sqlalchemy import text
    if not artwork or content.image_id:
        return
    stem, ext = os.path.splitext(artwork)
    sizes = [stem + ARTWORK_SMALL + ext, stem + ARTWORK_MEDIUM + ext]
    if not all(os.path.exists(size) for size in sizes):
        return
    image_id = (db.session.execute(text("SELECT MAX(image_id) FROM image")).scalar() or 0) + 1
    path = f"/{pioneer}/{ARTWORK_DIR}/{image_id // ARTWORK_PER_FOLDER + 1:05d}/{ARTWORK_PREFIX}{image_id}{ext}"
    on_drive = os.path.join(drive, path.lstrip("/"))
    os.makedirs(os.path.dirname(on_drive), exist_ok=True)
    shutil.copyfile(sizes[0], on_drive)
    shutil.copyfile(sizes[1], os.path.splitext(on_drive)[0] + ARTWORK_MEDIUM + ext)
    db.session.execute(text("INSERT INTO image (image_id, path) VALUES (:id, :path)"), {"id": image_id, "path": path})
    content.image_id = image_id


class Tables:
    def __init__(self, db):
        from pyrekordbox.onelibrary import models
        self.db = db
        self.kinds = {"artist": (models.Artist, db.add_artist), "album": (models.Album, db.add_album),
                      "genre": (models.Genre, db.add_genre), "key": (models.Key, db.add_key)}
        self.found = {}

    def row_id(self, kind, name):
        name = (name or "").strip()
        if not name:
            return None
        if (kind, name) not in self.found:
            model, add = self.kinds[kind]
            row = self.db.query(model).filter_by(name=name).first() or add(name)
            self.db.flush()
            self.found[(kind, name)] = getattr(row, f"{kind}_id")
        return self.found[(kind, name)]


def audio_details(path):
    from mutagen import File
    info = File(path).info
    return {"length": int(info.length), "bitrate": int(getattr(info, "bitrate", 0) // 1000),
            "samplingRate": int(info.sample_rate),
            "bitDepth": int(getattr(info, "bits_per_sample", 0) or DEFAULT_BIT_DEPTH)}


def folder_id(db, models, names, create=True):
    parent = TOP_LEVEL
    for name in names:
        found = db.query(models.Playlist).filter_by(playlist_id_parent=parent, attribute=FOLDER_ATTRIBUTE, name=name).first()
        if found is None and not create:
            return None
        parent = (found or db.add_playlist_folder(name, parent_id=parent)).playlist_id
    return parent


def close_gap(db, models, playlist):
    later = db.query(models.Playlist).filter(models.Playlist.playlist_id_parent == playlist.playlist_id_parent,
                                             models.Playlist.sequenceNo > playlist.sequenceNo)
    for sibling in later:
        sibling.sequenceNo -= 1


def move_playlist(db, models, playlist, parent):
    close_gap(db, models, playlist)
    playlist.sequenceNo = db.query(models.Playlist).filter_by(playlist_id_parent=parent).count() + 1
    playlist.playlist_id_parent = parent


def send_last(db, models, name):
    for playlist in db.query(models.Playlist).filter_by(attribute=PLAYLIST_ATTRIBUTE, name=name).all():
        close_gap(db, models, playlist)
        others = db.query(models.Playlist.sequenceNo).filter(
            models.Playlist.playlist_id_parent == playlist.playlist_id_parent,
            models.Playlist.playlist_id != playlist.playlist_id)
        playlist.sequenceNo = max((number for (number,) in others), default=FIRST_SLOT - 1) + 1
        db.flush()


def arrange(db, models, levels):
    for level in levels:
        parent = folder_id(db, models, level.get("folder") or [], create=False)
        if parent is None:
            continue
        held = db.query(models.Playlist).filter_by(playlist_id_parent=parent)
        rows = list(held.order_by(models.Playlist.sequenceNo, models.Playlist.playlist_id))
        named = {}
        for row in rows:
            named.setdefault((FOLDER if row.attribute == FOLDER_ATTRIBUTE else PLAYLIST, fold(row.name)), row)
        keys = dict.fromkeys((kind, fold(name)) for kind, name in level.get("items") or [])
        wanted = iter([named[key] for key in keys if key in named])
        placed = {row.playlist_id for key, row in named.items() if key in keys}
        for number, row in enumerate(rows, FIRST_SLOT):
            (next(wanted) if row.playlist_id in placed else row).sequenceNo = number
    db.flush()


def delete_playlist(db, models, playlist):
    db.query(models.PlaylistContent).filter_by(playlist_id=playlist.playlist_id).delete()
    close_gap(db, models, playlist)
    db.delete(playlist)
    db.flush()


def titles_in(db, models, playlist):
    held = db.query(models.Content.title).join(
        models.PlaylistContent, models.PlaylistContent.content_id == models.Content.content_id)
    return {fold(title or "") for (title,) in held.filter(models.PlaylistContent.playlist_id == playlist.playlist_id)}


def repeats(db, models, group):
    titles = {playlist.playlist_id: titles_in(db, models, playlist) for playlist in group}
    filled = any(titles.values())
    kept, stray = [], []
    for playlist in group:
        held = titles[playlist.playlist_id]
        if held in kept or (filled and not held):
            stray.append(playlist)
        else:
            kept.append(held)
    return stray


def drop_copies(db, models, written):
    groups = {}
    newest_first = models.Playlist.playlist_id.desc()
    for playlist in db.query(models.Playlist).filter_by(attribute=PLAYLIST_ATTRIBUTE).order_by(newest_first):
        groups.setdefault(playlist.name, []).append(playlist)
    removed = 0
    for name, group in groups.items():
        if name in written.values():
            stray = [playlist for playlist in group if playlist.playlist_id not in written]
        else:
            stray = repeats(db, models, group)
        for playlist in stray:
            delete_playlist(db, models, playlist)
            removed += 1
    return removed


def fill_blanks(db):
    from sqlalchemy import text
    for table, columns in BLANKS.items():
        for column, blank in columns.items():
            db.session.execute(text(f"UPDATE {table} SET {column} = :blank WHERE {column} IS NULL"), {"blank": blank})


def prune_strays(folder):
    for name in os.listdir(folder):
        for suffix in (PDB_BACKUP, SYNC_CORE_BACKUP):
            if name.endswith(suffix) and not os.path.exists(os.path.join(folder, name[:-len(suffix)])):
                os.remove(os.path.join(folder, name))


def mirror_pdb(db, models, drive, saved):
    path = pdb_path(drive)
    if path is None:
        return
    with open(path, "rb") as f:
        data = f.read()
    _, nodes = library_rows(db, models)
    out, _ = devicesql.mirror(data, devicesql.snapshot(db, models, nodes))
    if out == data:
        return
    shutil.copy2(path, saved + PDB_BACKUP)
    with open(path + TEMPORARY, "wb") as f:
        f.write(out)
    os.replace(path + TEMPORARY, path)


def write_baseline(db, library, saved):
    from sqlalchemy import text
    core = os.path.join(os.path.dirname(library), SYNC_CORE)
    if os.path.exists(core):
        shutil.copy2(core, saved + SYNC_CORE_BACKUP)
    db.session.execute(text("PRAGMA wal_checkpoint(TRUNCATE)"))
    shutil.copyfile(library, core + TEMPORARY)
    os.replace(core + TEMPORARY, core)
    for suffix in SIDECARS:
        if os.path.exists(core + suffix):
            os.remove(core + suffix)


def mirror(db, models, drive, library, saved):
    prune_strays(os.path.dirname(saved))
    mirror_pdb(db, models, drive, saved)
    write_baseline(db, library, saved)


def put_playlist(db, models, name, parent, content_ids):
    named = db.query(models.Playlist).filter_by(attribute=PLAYLIST_ATTRIBUTE, name=name)
    playlist = named.filter_by(playlist_id_parent=parent).first()
    if playlist is None and named.count() == 1:
        playlist = named.one()
        move_playlist(db, models, playlist, parent)
    wanted = list(enumerate(content_ids, 1))
    if playlist is None:
        playlist = db.add_playlist(name, parent_id=parent)
    else:
        entry = models.PlaylistContent
        held = db.query(entry).filter_by(playlist_id=playlist.playlist_id)
        if held.with_entities(entry.sequenceNo, entry.content_id).order_by(entry.sequenceNo).all() == wanted:
            return playlist.playlist_id
        held.delete()
    # Flush the membership rows together, keeping rekordbox's one-based order.
    for number, content_id in wanted:
        db.add(models.PlaylistContent(playlist_id=playlist.playlist_id, content_id=content_id, sequenceNo=number))
    db.flush()
    return playlist.playlist_id


def write_analysis(path, data, added):
    if not added:
        try:
            with open(path, "rb") as current:
                if current.read(len(data) + 1) == data:
                    return
        except FileNotFoundError:
            pass
        else:
            replace(path, data)
            return
    with open(path, "wb") as output:
        output.write(data)


def free_space(drive):
    return shutil.disk_usage(drive).free


def audio_digest(path):
    """Compare decoded audio independently of tags, artwork and container headers."""
    try:
        command = FfmpegRunner().command("-v", "error", "-xerror", "-nostdin", "-i", path,
                                         "-map", "0:a:0", "-c:a", "pcm_f32le", "-f", "hash", "-", write=False)
        return subprocess.run(command, capture_output=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return None


def same_audio(path, candidate):
    try:
        if filecmp.cmp(path, candidate, shallow=False):
            return True
    except OSError:
        return False
    digest = audio_digest(path)
    return bool(digest and digest == audio_digest(candidate))


def usb_title(path):
    stem = os.path.splitext(os.path.basename(path))[0]
    return slug(readable_title(re.sub(r"( \(\d+\))+$", "", stem)))


def copy_plan(drive, tracks, tags_io, library=None, unlock=True):
    plan, missing, needed = {}, [], 0
    candidates = {}
    occupied = {}
    rows = read_library(library, unlock) if library else None
    for row in rows[0].values() if rows else ():
        old = row["path"]
        if old and ".." not in old.split("/"):
            occupied[fold(old)] = (old, on_drive(drive, old))
            candidates.setdefault(usb_title(old), []).append(old)
    for key, track in tracks.items():
        path = track["path"]
        if not os.path.exists(path):
            missing.append(path)
            continue
        artist, album = tags_io.read_artist(path), tags_io.read_frame(path, "album")
        target = device_path(os.path.basename(path), artist, album)
        preferred = target
        title = usb_title(path)
        stem, extension = os.path.splitext(preferred)
        number = 2
        checked = set()
        while True:
            target, candidate = occupied.get(fold(target), (target, on_drive(drive, target)))
            if not os.path.exists(candidate):
                break
            if same_audio(path, candidate):
                break
            checked.add(fold(target))
            target = f"{stem} ({number}){extension}"
            number += 1

        copy = not os.path.exists(candidate)
        if copy and title:
            for old in candidates.get(title, ()):
                if fold(old) not in checked and same_audio(path, occupied[fold(old)][1]):
                    target, copy = old, False
                    break
        if copy:
            occupied[fold(target)] = (target, path)
            candidates.setdefault(title, []).append(target)
            needed += os.path.getsize(path)
        destination = on_drive(drive, target)
        reused = not copy and target != preferred
        plan[key] = {"artist": artist, "album": album, "target": target, "on_drive": destination,
                     "copy": copy, "reused": reused}
    return plan, missing, needed


def megabytes(size):
    return f"{size / 1_000_000:,.0f} MB"


def export(request, backup_dir=BACKUP_DIR, tags_io=None, progress=lambda done, total, name: None,
           analysis_of=rekordbox_analysis, unlock=True, free=free_space, running=rekordbox_running,
           ids_of=rekordbox_ids):
    drive = request.get("drive") or ""
    library = library_path(drive)
    if library is None and pdb_path(drive):
        return {"error": NO_LIBRARY}
    if running():
        return {"error": RUNNING}
    try:
        from pyrekordbox.onelibrary import OneLibrary, models
        from sqlalchemy import text
    except ImportError:
        return {"error": NO_PYREKORDBOX}
    if tags_io is None:
        from ..metadata.tags import TagIO
        tags_io = TagIO()
    playlists = request.get("playlists") or []
    tracks = {}
    for playlist in playlists:
        for track in playlist.get("tracks") or []:
            tracks.setdefault(fold(track["path"]), track)
    plan, missing, needed = copy_plan(drive, tracks, tags_io, library, unlock)
    room = free(drive)
    if needed > room:
        return {"error": f"Not enough space on {os.path.basename(drive.rstrip(os.sep))}: "
                         f"{megabytes(needed)} needed, {megabytes(room)} free."}
    source = analysis_of([t["path"] for t in tracks.values()]) if request.get("rekordbox") else {}
    home = ids_of() if request.get("rekordbox") and library is None else {}
    if library is None:
        try:
            library = setup(drive, request.get("format"), home.get(TAGS_ID, 0), unlock)
        except Unprepared as exc:
            return {"error": f"{NO_SETUP} {exc}"}
    pioneer = os.path.relpath(library, drive).split(os.sep)[0]

    saved = backup(library, backup_dir)
    db = OneLibrary(library, unlock=unlock)
    try:
        tables = Tables(db)
        sample = db.query(models.Content).first()
        taken = {row[0] for row in db.query(models.Content.analysisDataFilePath)}
        reconnect_analysis(db, models, drive, pioneer, taken)
        today = datetime.datetime.now()
        day = today.strftime("%Y-%m-%d")
        ids, written_paths, copied = {}, {}, 0
        for done, (key, track) in enumerate(tracks.items(), 1):
            path = track["path"]
            progress(done, len(tracks), os.path.basename(path))
            if key not in plan:
                continue
            artist, album, target, on_drive = (plan[key][k] for k in ("artist", "album", "target", "on_drive"))
            if target in written_paths:
                ids[key] = written_paths[target]
                continue
            if plan[key]["copy"]:
                os.makedirs(os.path.dirname(on_drive), exist_ok=True)
                shutil.copyfile(path, on_drive)
                copied += 1
            content = db.query(models.Content).filter_by(path=target).first()
            added = content is None
            if added:
                content = models.Content(
                    path=target, fileName=os.path.basename(target), fileSize=os.path.getsize(path),
                    fileType=file_type(path), subtitle="", trackNo=0, discNo=0, artist_id_lyricist=0, color_id=0,
                    djComment="", rating=0, releaseYear=0, releaseDate=today, dateCreated=today, dateAdded=today, isrc="",
                    djPlayCount=0, isHotCueAutoLoadOn=1, isKuvoDeliverStatusOn=1, kuvoDeliveryComment="",
                    masterDbId=sample.masterDbId if sample else home.get(LIBRARY_ID, 0),
                    masterContentId=zlib.crc32(key.encode("utf-8")),
                    contentLink=sample.contentLink if sample else CONTENT_LINK, hasModified=0, cueUpdateCount=0,
                    analysisDataUpdateCount=0, informationUpdateCount=0,
                    analysisDataFilePath=analysis_path(pioneer, target, taken), **audio_details(path))
            else:
                taken.discard(content.analysisDataFilePath)
                wanted = analysis_path(pioneer, target, taken)
                if wanted != content.analysisDataFilePath:
                    rehome(drive, content.analysisDataFilePath, wanted)
                    content.analysisDataFilePath = wanted
            taken.add(content.analysisDataFilePath)
            content.title = tags_io.read_title(path) or os.path.splitext(os.path.basename(path))[0]
            content.artist_id_artist = tables.row_id("artist", artist)
            content.album_id = tables.row_id("album", album)
            content.genre_id = tables.row_id("genre", tags_io.read_frame(path, "genre"))
            tag_key, tag_bpm = tags_io.read_pair(path)
            content.key_id = tables.row_id("key", track.get("key") or tag_key)
            content.bpmx100 = round(float(track.get("bpm") or tag_bpm or 0) * 100)
            linked = source.get(key) or {}
            if linked.get(MASTER_ID):
                content.masterContentId = linked[MASTER_ID]
            base = os.path.join(drive, content.analysisDataFilePath.lstrip("/"))[:-3]
            marks, grid = track.get("marks") or [], track.get("grid") or []
            if plan[key]["reused"] and not added:
                old_marks, old_grid = analysis(base + "DAT")
                marks, grid = marks or old_marks, grid or old_grid
                linked = {**{ext: contents(base + ext) for ext in CARRIED}, **linked}
            files = analysis_files(target, marks, grid, linked)
            full = "2EX" in files or os.path.exists(base + "2EX")
            content.analysedBits = ANALYSED_FULL if full else ANALYSED_PLAIN
            os.makedirs(os.path.dirname(base), exist_ok=True)
            for ext, data in files.items():
                write_analysis(base + ext, data, added)
            if added:
                db.add(content)
            db.flush()
            put_artwork(db, drive, pioneer, content, linked.get(ARTWORK))
            if added:
                # rekordbox stores a plain day and an empty release date, which pyrekordbox's date column cannot write.
                db.session.execute(text("UPDATE content SET dateCreated = :day, dateAdded = :day, releaseDate = '' "
                                        "WHERE content_id = :id"), {"day": day, "id": content.content_id})
            ids[key] = written_paths[target] = content.content_id
        written = {}
        for playlist in playlists:
            wanted = list(dict.fromkeys(ids[k] for t in playlist.get("tracks") or [] if (k := fold(t["path"])) in ids))
            placed = put_playlist(db, models, playlist["name"], folder_id(db, models, playlist.get("folder") or []), wanted)
            written[placed] = playlist["name"]
        removed = drop_copies(db, models, written)
        arrange(db, models, request.get("order") or [])
        send_last(db, models, LAST_PLAYLIST)
        db.flush()
        fill_blanks(db)
        db.update_content_count()
        db.commit()
        mirror(db, models, drive, library, saved)
        return {"playlists": len(playlists), "tracks": len(written_paths), "copied": copied, "missing": missing,
                "removed": removed, "backup": saved}
    except Exception as exc:  # reported to the UI; the backup stays in place
        db.rollback()
        return {"error": str(exc), "backup": saved}
    finally:
        db.close()


def remove_playlists(request, backup_dir=BACKUP_DIR, unlock=True, running=rekordbox_running):
    drive = request.get("drive") or ""
    library = library_path(drive)
    if library is None:
        return {"error": NO_LIBRARY}
    if running():
        return {"error": RUNNING}
    try:
        from pyrekordbox.onelibrary import OneLibrary, models
        from sqlalchemy.exc import SQLAlchemyError
    except ImportError:
        return {"error": NO_PYREKORDBOX}
    saved = backup(library, backup_dir)
    db = OneLibrary(library, unlock=unlock)
    try:
        gone = 0
        for item in request["remove"]:
            parent = folder_id(db, models, item.get("folder") or [], create=False)
            found = parent is not None and db.query(models.Playlist).filter_by(
                playlist_id_parent=parent, attribute=PLAYLIST_ATTRIBUTE, name=item["name"]).first()
            if found:
                delete_playlist(db, models, found)
                gone += 1
        db.commit()
        mirror(db, models, drive, library, saved)
        return {"gone": gone, "backup": saved}
    except (SQLAlchemyError, OSError, devicesql.NoRoom) as exc:
        db.rollback()
        return {"error": str(exc), "backup": saved}
    finally:
        db.close()


def export_from_file(request_path):
    request = load_request(request_path, MARKER)
    if request is None:
        return

    def progress(done, total, name):
        emit(PROGRESS_MARKER, {"done": done, "total": total, "name": name})

    emit(MARKER, remove_playlists(request) if "remove" in request else export(request, progress=progress))
