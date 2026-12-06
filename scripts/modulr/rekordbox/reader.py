"""Read-only listing of the files rekordbox knows about.

Prints one line for Audio/Rekordbox/RekordboxLibrary.swift:
  REKORDBOX: {"tracks": [{"path", "cues", "playlists"}], "error"?}

analysis() also gives rekordbox's own BPM and key per file, for the
"BPM and key from rekordbox" setting.

The live master.db is never opened: it is copied (with its -wal and -shm
sidecars) to a temporary folder and the copy is read, so rekordbox can be
running and nothing can be written back.
"""
import json
import os
import shutil
import tempfile
from collections import Counter
from contextlib import contextmanager

from ..metadata.naming import bpm_value

MARKER = "REKORDBOX: "
DEFAULT_DB = os.path.expanduser("~/Library/Pioneer/rekordbox/master.db")
SIDECARS = ("-wal", "-shm")


def summarise(contents, cues, playlist_songs):
    """Tracks with a real file path, plus how many cues and playlist slots use each."""
    cue_counts = Counter(str(c.ContentID) for c in cues)
    playlist_counts = Counter(str(s.ContentID) for s in playlist_songs)
    tracks = []
    for c in contents:
        path = getattr(c, "FolderPath", None)
        if not path or not path.startswith("/") or getattr(c, "rb_local_deleted", 0):
            continue
        cid = str(c.ID)
        tracks.append({"path": path, "cues": cue_counts[cid], "playlists": playlist_counts[cid]})
    return tracks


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
            return {"tracks": summarise(db.get_content(), db.get_cue(), db.get_playlist_songs())}
    except Unavailable as exc:
        return {"tracks": [], "error": str(exc)}
    except Exception as exc:  # reported to the UI; duplicates still work without rekordbox
        return {"tracks": [], "error": f"could not read rekordbox: {exc}"}


def fold(path):
    """Paths compare case-insensitively on the default macOS volume."""
    return os.path.normpath(path).lower()


def analysed(contents, key_names):
    """{folded path: (path, key, bpm)} for tracks rekordbox has analysed.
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
            return analysed(db.get_content(), {str(k.ID): k.ScaleName for k in db.get_key()})
    except Exception:  # no rekordbox means Modulr's own analyser is used
        return {}


def print_tracks():
    print(MARKER + json.dumps(read()), flush=True)
