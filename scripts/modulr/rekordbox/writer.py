"""Send a Modulr playlist into the rekordbox collection.

Reads a JSON request file: {"name", "paths": [...], "previous_id"?}
Prints one line for Audio/Rekordbox/RekordboxLibrary.swift:
  REKORDBOX_SENT: {"playlist_id", "linked", "added", "missing": [...], "backup", "error"?}

The only code in Modulr that writes to rekordbox. master.db is backed up
before every write, and pyrekordbox refuses to commit while rekordbox runs.
Tracks already in the collection are linked as they are, so cues and
analysis are untouched; unknown files are added as new collection entries.
"""
import json
import os
import shutil
import time

from .reader import DEFAULT_DB, SIDECARS

MARKER = "REKORDBOX_SENT: "
BACKUP_DIR = os.path.expanduser("~/Library/Application Support/Modulr/rekordbox-backups")
BACKUP_KEEP = 5
BACKUP_PREFIX = "master-"
BACKUP_SUFFIX = ".db"


def fold(path):
    """Paths compare case-insensitively on the default macOS volume."""
    return os.path.normpath(path).lower()


def plan(paths, known, exists=os.path.exists):
    """Split playlist paths, in order, into linked / added / missing.

    `known` maps fold(path) to the collection entry for that file. Returns
    (steps, missing) where steps is [("link", entry) | ("add", path)].
    Repeated paths are kept once, at their first position.
    """
    steps, missing, seen = [], [], set()
    for path in paths:
        key = fold(path)
        if key in seen:
            continue
        seen.add(key)
        if key in known:
            steps.append(("link", known[key]))
        elif exists(path):
            steps.append(("add", path))
        else:
            missing.append(path)
    return steps, missing


def stale_backups(names, keep=BACKUP_KEEP):
    """Backup file names beyond the newest `keep`. Names sort by timestamp."""
    ours = sorted(n for n in names if n.startswith(BACKUP_PREFIX) and n.endswith(BACKUP_SUFFIX))
    return ours[:-keep] if keep > 0 else ours


def backup(db_path, backup_dir=BACKUP_DIR):
    os.makedirs(backup_dir, exist_ok=True)
    name = f"{BACKUP_PREFIX}{time.strftime('%Y%m%d-%H%M%S')}{BACKUP_SUFFIX}"
    target = os.path.join(backup_dir, name)
    shutil.copy2(db_path, target)
    for suffix in SIDECARS:
        if os.path.exists(db_path + suffix):
            shutil.copy2(db_path + suffix, target + suffix)
    for old in stale_backups(os.listdir(backup_dir)):
        for suffix in ("",) + SIDECARS:
            try:
                os.remove(os.path.join(backup_dir, old + suffix))
            except FileNotFoundError:
                pass
    return target


def send(request, db_path=DEFAULT_DB, backup_dir=BACKUP_DIR):
    name = (request.get("name") or "").strip()
    paths = request.get("paths") or []
    if not name or not paths:
        return {"error": "playlist has no name or no tracks"}
    if not os.path.exists(db_path):
        return {"error": "rekordbox library not found"}
    try:
        try:
            from pyrekordbox import MasterDatabase as Database
        except ImportError:
            from pyrekordbox import Rekordbox6Database as Database
    except ImportError:
        return {"error": "pyrekordbox is not installed; run scripts/setup.sh"}

    saved = backup(db_path, backup_dir)
    db = Database(path=db_path)
    try:
        known = {fold(c.FolderPath): c for c in db.get_content()
                 if c.FolderPath and c.FolderPath.startswith("/")}
        steps, missing = plan(paths, known)
        if not steps:
            return {"error": "none of the playlist's files exist", "missing": missing}

        previous = request.get("previous_id")
        if previous:
            old = db.get_playlist(ID=previous)
            if old is not None:
                db.delete_playlist(old)

        playlist = db.create_playlist(name)
        linked = added = 0
        for kind, item in steps:
            if kind == "add":
                title = os.path.splitext(os.path.basename(item))[0]
                item = db.add_content(item, Title=title)
                added += 1
            else:
                linked += 1
            db.add_to_playlist(playlist, item)
        playlist_id = str(playlist.ID)
        db.commit()
        return {"playlist_id": playlist_id, "linked": linked, "added": added,
                "missing": missing, "backup": saved}
    except Exception as exc:  # reported to the UI; the backup stays in place
        return {"error": str(exc), "backup": saved}
    finally:
        db.close()


def send_from_file(request_path):
    try:
        with open(request_path, encoding="utf-8") as f:
            request = json.load(f)
    except (OSError, ValueError) as exc:
        print(MARKER + json.dumps({"error": f"bad request file: {exc}"}), flush=True)
        return
    print(MARKER + json.dumps(send(request)), flush=True)
