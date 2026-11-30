"""Read-only listing of the files rekordbox knows about.

Prints one line for Audio/Rekordbox/RekordboxLibrary.swift:
  REKORDBOX: {"tracks": [{"path", "cues", "playlists"}], "error"?}

The live master.db is never opened: it is copied (with its -wal and -shm
sidecars) to a temporary folder and the copy is read, so rekordbox can be
running and nothing can be written back.
"""
import json
import os
import shutil
import tempfile
from collections import Counter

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


def read(db_path=DEFAULT_DB):
    if not os.path.exists(db_path):
        return {"tracks": [], "error": "rekordbox library not found"}
    try:
        try:
            from pyrekordbox import MasterDatabase as Database
        except ImportError:
            from pyrekordbox import Rekordbox6Database as Database
    except ImportError:
        return {"tracks": [], "error": "pyrekordbox is not installed; run scripts/setup.sh"}

    work = tempfile.mkdtemp(prefix="modulr-rekordbox-")
    try:
        copy = os.path.join(work, "master.db")
        shutil.copy2(db_path, copy)
        for suffix in SIDECARS:
            if os.path.exists(db_path + suffix):
                shutil.copy2(db_path + suffix, copy + suffix)
        db = Database(path=copy)
        try:
            tracks = summarise(db.get_content(), db.get_cue(), db.get_playlist_songs())
        finally:
            db.close()
        return {"tracks": tracks}
    except Exception as exc:  # reported to the UI; duplicates still work without rekordbox
        return {"tracks": [], "error": f"could not read rekordbox: {exc}"}
    finally:
        shutil.rmtree(work, ignore_errors=True)


def print_tracks():
    print(MARKER + json.dumps(read()), flush=True)
