"""Backups of the rekordbox database and its analysis files taken before
Modulr writes to them, rotated so the newest few and one per recent day are kept.
"""
import os
import shutil
import time

from .reader import SIDECARS, copy_with_sidecars

BACKUP_DIR = os.path.expanduser("~/Library/Application Support/Modulr/rekordbox-backups")
BACKUP_KEEP = 5
BACKUP_DAYS = 7
BACKUP_PREFIX = "master-"
BACKUP_SUFFIX = ".db"
ANALYSIS_PREFIX = "analysis-"
DAY_LENGTH = len("YYYYMMDD")


def stale_backups(names, keep=BACKUP_KEEP, days=BACKUP_DAYS, prefix=BACKUP_PREFIX, suffix=BACKUP_SUFFIX):
    """Backup names to delete: all but the newest `keep` and the first
    backup of each of the newest `days` days. Names sort by timestamp."""
    ours = sorted(n for n in names if n.startswith(prefix) and n.endswith(suffix))
    kept = set(ours[-keep:]) if keep > 0 else set()
    first_of_day = {}
    for name in ours:
        first_of_day.setdefault(name[len(prefix):len(prefix) + DAY_LENGTH], name)
    for day in sorted(first_of_day)[-days:] if days > 0 else []:
        kept.add(first_of_day[day])
    return [n for n in ours if n not in kept]


def backup(db_path, backup_dir=BACKUP_DIR):
    os.makedirs(backup_dir, exist_ok=True)
    name = f"{BACKUP_PREFIX}{time.strftime('%Y%m%d-%H%M%S')}{BACKUP_SUFFIX}"
    target = os.path.join(backup_dir, name)
    # Two writes in one second: the earlier copy is the state worth keeping.
    if not os.path.exists(target):
        copy_with_sidecars(db_path, target)
    for old in stale_backups(os.listdir(backup_dir)):
        for suffix in ("",) + SIDECARS:
            try:
                os.remove(os.path.join(backup_dir, old + suffix))
            except FileNotFoundError:
                pass
    return target


def backup_analysis(paths, share_dir, backup_dir=BACKUP_DIR):
    """Copies analysis files into one dated folder, each at its place under
    rekordbox's share folder, and drops the stale folders."""
    folder = os.path.join(backup_dir, f"{ANALYSIS_PREFIX}{time.strftime('%Y%m%d-%H%M%S')}")
    for path in paths:
        target = os.path.join(folder, os.path.relpath(path, share_dir))
        os.makedirs(os.path.dirname(target), exist_ok=True)
        # Two writes in one second: the earlier copy is the state worth keeping.
        if not os.path.exists(target):
            shutil.copy2(path, target)
    for old in stale_backups(os.listdir(backup_dir), prefix=ANALYSIS_PREFIX, suffix=""):
        shutil.rmtree(os.path.join(backup_dir, old), ignore_errors=True)
    return folder
