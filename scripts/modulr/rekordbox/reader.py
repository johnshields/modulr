"""Read-only view of rekordbox: which files it uses (REKORDBOX line for
RekordboxLibrary.swift), its playlists (REKORDBOX_PLAYLISTS line for
RekordboxPlaylist.swift) and its BPM and key per file. Only a copy of
master.db is read, so rekordbox can stay open.
"""
import json
import os
import shutil
import tempfile
from collections import Counter
from contextlib import contextmanager

from ..metadata.naming import bpm_value

MARKER = "REKORDBOX: "
PLAYLISTS_MARKER = "REKORDBOX_PLAYLISTS: "
# rekordbox's Attribute for an ordinary playlist; folders and smart playlists have others.
PLAYLIST_ATTRIBUTE = 0
DEFAULT_DB = os.path.expanduser("~/Library/Pioneer/rekordbox/master.db")
SIDECARS = ("-wal", "-shm")


# rekordbox's hot cue palette has codes 1-62; 0 or none is the default color.
PALETTE_SIZE = 62
# rekordbox's own settings, holding the per-pad color scheme it shows for uncolored cues.
SETTINGS_JSON = os.path.expanduser("~/Library/Application Support/Pioneer/rekordbox6/rekordbox_export_settings.json")


def pad_colors(path=SETTINGS_JSON):
    """{"A": [r, g, b], ...} from the pad color scheme selected in rekordbox,
    or {} when the settings are missing or unreadable."""
    try:
        with open(path, encoding="utf-8") as f:
            scheme = json.load(f)["hotCueColor"]
        chosen = next(p for p in scheme["pallets"] if p.get("name") == scheme.get("selectPallet"))
        return {pad: [int(rgb["red"]), int(rgb["green"]), int(rgb["blue"])]
                for pad, rgb in chosen.items() if pad != "name" and isinstance(rgb, dict)}
    except (OSError, ValueError, KeyError, StopIteration, TypeError):
        return {}


def marks(cues):
    """{content id: [{"ms", "kind", "end"?}]} in time order, for the waveform.
    Kind 0 is a memory cue; 1-3 and 5-9 are hot cue pads A-H; "end" marks a loop."""
    out = {}
    for c in cues:
        ms = getattr(c, "InMsec", None)
        if ms is None or ms < 0:
            continue
        mark = {"ms": int(ms), "kind": int(getattr(c, "Kind", 0) or 0)}
        color = getattr(c, "ColorTableIndex", None)
        if color and 1 <= color <= PALETTE_SIZE:
            mark["color"] = int(color)
        end = getattr(c, "OutMsec", None)
        if end is not None and end > ms:
            mark["end"] = int(end)
        out.setdefault(str(c.ContentID), []).append(mark)
    for found in out.values():
        found.sort(key=lambda m: m["ms"])
    return out


# rekordbox keeps its analysis files in "share" beside the database; the beat grid is their PQTZ tag.
SHARE_DIR = "share"
GRID_TAG = "PQTZ"
# How far a beat may sit from where its run's tempo puts it before a new run starts.
GRID_DRIFT_S = 0.005


def grid_runs(times, bpms, beats):
    """A beat grid as runs of one tempo: [[first beat in seconds, bpm, beats,
    the first beat's place in its bar (1-4)], ...]."""
    runs = []
    for time, bpm, beat in zip(times, bpms, beats):
        time, bpm = float(time), float(bpm)
        if bpm <= 0:
            continue
        if runs and runs[-1][1] == bpm and abs(runs[-1][0] + runs[-1][2] * 60 / bpm - time) <= GRID_DRIFT_S:
            runs[-1][2] += 1
        else:
            runs.append([round(time, 3), bpm, 1, int(beat)])
    return runs


def grids(contents, share_dir):
    """{content id: grid runs} for the tracks whose analysis file holds a beat grid."""
    try:
        from pyrekordbox.anlz import AnlzFile
    except ImportError:
        return {}
    out = {}
    for c in contents:
        relative = (getattr(c, "AnalysisDataPath", None) or "").lstrip("/")
        path = os.path.join(share_dir, relative)
        if not relative or not os.path.exists(path):
            continue
        try:
            tag = next((t for t in AnlzFile.parse_file(path).tags if t.type == GRID_TAG), None)
        except Exception:  # an unreadable analysis file only costs that track its grid
            continue
        runs = grid_runs(tag.get_times(), tag.get_bpms(), tag.get_beats()) if tag is not None else []
        if runs:
            out[str(c.ID)] = runs
    return out


def summarize(contents, cues, playlist_songs, track_grids=None):
    """Tracks with a real file path, how many cues and playlist slots use each,
    the cue marks and, when given, the beat grid."""
    cue_counts = Counter(str(c.ContentID) for c in cues)
    cue_marks = marks(cues)
    playlist_counts = Counter(str(s.ContentID) for s in playlist_songs)
    tracks = []
    for c in contents:
        path = getattr(c, "FolderPath", None)
        if not path or not path.startswith("/") or getattr(c, "rb_local_deleted", 0):
            continue
        cid = str(c.ID)
        track = {"path": path, "cues": cue_counts[cid], "playlists": playlist_counts[cid],
                 "marks": cue_marks.get(cid, [])}
        if track_grids and cid in track_grids:
            track["grid"] = track_grids[cid]
        tracks.append(track)
    return tracks


def folder_names(playlist, by_id):
    names, parent = [], by_id.get(str(playlist.ParentID))
    while parent is not None and len(names) < len(by_id):
        names.insert(0, parent.Name or "")
        parent = by_id.get(str(parent.ParentID))
    return names


def playlist_rows(playlists):
    """Ordinary playlists as [{"id", "name", "folder", "paths"}]: the tracks
    with a real file path, in playlist order, and the folder each sits in."""
    names = {str(p.ID): p.Name or "" for p in playlists}
    rows = []
    for p in playlists:
        if p.Attribute != PLAYLIST_ATTRIBUTE or getattr(p, "rb_local_deleted", 0):
            continue
        songs = sorted(p.Songs, key=lambda s: s.TrackNo or 0)
        paths = [s.Content.FolderPath for s in songs
                 if s.Content is not None and (s.Content.FolderPath or "").startswith("/")]
        rows.append({"id": str(p.ID), "name": p.Name or "", "folder": names.get(str(p.ParentID), ""),
                     "paths": paths})
    return rows


def database_class():
    """pyrekordbox's database class (newer or older name), or None when missing."""
    try:
        try:
            from pyrekordbox import MasterDatabase as Database
        except ImportError:
            from pyrekordbox import Rekordbox6Database as Database
    except ImportError:
        return None
    return Database


def copy_with_sidecars(db_path, target):
    """Copy the database plus any -wal / -shm sidecar next to it."""
    shutil.copy2(db_path, target)
    for suffix in SIDECARS:
        if os.path.exists(db_path + suffix):
            shutil.copy2(db_path + suffix, target + suffix)


class Unavailable(Exception):
    """rekordbox's library cannot be read; the message says why."""


@contextmanager
def open_copy(db_path=DEFAULT_DB):
    """A pyrekordbox database on a temporary copy, removed afterwards."""
    if not os.path.exists(db_path):
        raise Unavailable("rekordbox library not found")
    Database = database_class()
    if Database is None:
        raise Unavailable("pyrekordbox is not installed; run scripts/setup.sh")
    work = tempfile.mkdtemp(prefix="modulr-rekordbox-")
    try:
        copy = os.path.join(work, "master.db")
        copy_with_sidecars(db_path, copy)
        db = Database(path=copy)
        try:
            yield db
        finally:
            db.close()
    finally:
        shutil.rmtree(work, ignore_errors=True)


def read(db_path=DEFAULT_DB):
    try:
        with open_copy(db_path) as db:
            contents = list(db.get_content())
            # The copy has no analysis files beside it; those are read where rekordbox keeps them.
            track_grids = grids(contents, os.path.join(os.path.dirname(db_path), SHARE_DIR))
            return {"tracks": summarize(contents, db.get_cue(), db.get_playlist_songs(), track_grids),
                    "pads": pad_colors()}
    except Unavailable as exc:
        return {"tracks": [], "error": str(exc)}
    except Exception as exc:  # reported to the UI; duplicates still work without rekordbox
        return {"tracks": [], "error": f"could not read rekordbox: {exc}"}


def fold(path):
    """Paths compare case-insensitively on the default macOS volume."""
    return os.path.normpath(path).lower()


def analyzed(contents, key_names):
    """{folded path: (path, key, bpm)} for tracks rekordbox has analyzed.
    BPM keeps rekordbox's decimals (127.5); whole tempos stay whole."""
    out = {}
    for c in contents:
        path = getattr(c, "FolderPath", None)
        key = key_names.get(str(c.KeyID)) if c.KeyID else None
        if not path or not path.startswith("/") or not c.BPM or not key or getattr(c, "rb_local_deleted", 0):
            continue
        out[fold(path)] = (path, key, bpm_value(c.BPM / 100))
    return out


def preferred(env=None):
    """True when the user picked rekordbox as the BPM and key source
    (MODULR_ANALYSIS_SOURCE, set by PythonRunner.swift)."""
    env = os.environ if env is None else env
    return env.get("MODULR_ANALYSIS_SOURCE") == "rekordbox"


def analysis(db_path=DEFAULT_DB):
    """rekordbox's BPM and key per file, or {} when its library cannot be read."""
    try:
        with open_copy(db_path) as db:
            return analyzed(db.get_content(), {str(k.ID): k.ScaleName for k in db.get_key()})
    except Exception:  # no rekordbox means Modulr's own analyzer is used
        return {}


def read_playlists(db_path=DEFAULT_DB):
    try:
        with open_copy(db_path) as db:
            return {"playlists": playlist_rows(list(db.get_playlist()))}
    except Unavailable as exc:
        return {"playlists": [], "error": str(exc)}
    except Exception as exc:  # reported in the import sheet
        return {"playlists": [], "error": f"could not read rekordbox: {exc}"}


def print_tracks():
    print(MARKER + json.dumps(read()), flush=True)


def print_playlists():
    print(PLAYLISTS_MARKER + json.dumps(read_playlists()), flush=True)
