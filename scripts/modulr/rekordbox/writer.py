"""Two-way sync of Modulr playlists with the rekordbox collection.

Reads a JSON request file:
  {"playlists": [{"uid", "name", "paths": [...],
                  "rekordbox_id"?, "base"?: {"name", "paths": [...]}}],
   "relocations"?: [{"from", "to"}]}
Prints one line for Audio/Rekordbox/RekordboxSync.swift:
  REKORDBOX_SYNC: {"playlists": [{"uid", "rekordbox_id", "name", "paths",
                                  "pushed", "pulled", "missing"}],
                   "relocated": [{"from", "to"}],
                   "skipped": [{"from", "to", "reason"}],
                   "notes": [{"from", "to", "note"}], "filled": n,
                   "backup"?, "error"?}

`relocations` are files Modulr renamed or moved. They are applied first,
the way rekordbox's own Relocate does it, so the collection entry keeps its
cues, beatgrid and playlist slots instead of showing as missing. A row with
"offset_ms" is a conversion to another format: the entry also takes the new
file's type, size and rates, and its cues and beatgrid shift by the offset.

`base` is what both sides held after the last sync. Each side is compared
with it, so an edit made in Modulr and one made in rekordbox both survive.
The returned name and paths are the merged result; the caller stores them
as the next base and applies them to the Modulr playlist.

The only code in Modulr that writes to rekordbox. Nothing is written, and
no backup is made, when rekordbox already matches. pyrekordbox refuses to
commit while rekordbox runs. Tracks already in the collection are linked
as they are, so cues and analysis are untouched; unknown files are added
as new collection entries.
"""
import json
import os
import time
from collections import Counter

from ..metadata.naming import strip_decorations
from .reader import DEFAULT_DB, SIDECARS, copy_with_sidecars, database_class

MARKER = "REKORDBOX_SYNC: "
BACKUP_DIR = os.path.expanduser("~/Library/Application Support/Modulr/rekordbox-backups")
BACKUP_KEEP = 5
BACKUP_DAYS = 7
BACKUP_PREFIX = "master-"
BACKUP_SUFFIX = ".db"
DAY_LENGTH = len("YYYYMMDD")


def fold(path):
    """Paths compare case-insensitively on the default macOS volume."""
    return os.path.normpath(path).lower()


def merge(base, mine, theirs):
    """Three-way merge of ordered path lists, compared by fold().

    One side unchanged since `base` -> the other side wins outright. Both
    changed -> `mine` keeps its order, loses what `theirs` removed, and
    gains what `theirs` added at the end. With no base the two playlists
    are meeting for the first time and `theirs` (rekordbox) is taken as it
    is; an empty `theirs` leaves `mine`.
    """
    if base is None:
        return list(theirs) if theirs else list(mine)
    b, m, t = ([fold(p) for p in side] for side in (base, mine, theirs))
    if t == b:
        return list(mine)
    if m == b:
        return list(theirs)
    base_set, mine_set, theirs_set = set(b), set(m), set(t)
    removed_by_theirs = base_set - theirs_set
    merged = [p for p in mine if fold(p) not in removed_by_theirs]
    merged += [p for p in theirs if fold(p) not in mine_set and fold(p) not in base_set]
    return merged


def merge_name(base, mine, theirs):
    if base is None:
        return theirs or mine
    if theirs == base:
        return mine
    return theirs if mine == base else mine


def dedupe(paths):
    seen, out = set(), []
    for p in paths:
        if fold(p) not in seen:
            seen.add(fold(p))
            out.append(p)
    return out


def stale_backups(names, keep=BACKUP_KEEP, days=BACKUP_DAYS):
    """Backup names to delete: all but the newest `keep` and the first
    backup of each of the newest `days` days. Names sort by timestamp."""
    ours = sorted(n for n in names if n.startswith(BACKUP_PREFIX) and n.endswith(BACKUP_SUFFIX))
    kept = set(ours[-keep:]) if keep > 0 else set()
    first_of_day = {}
    for name in ours:
        first_of_day.setdefault(name[len(BACKUP_PREFIX):len(BACKUP_PREFIX) + DAY_LENGTH], name)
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


PLAYLIST_ATTRIBUTE = 0


def adopt(db, name, claimed):
    """An unlinked Modulr playlist takes over the one rekordbox playlist of
    the same name, if there is exactly one and no other playlist claims it,
    so a second copy is not created beside it."""
    matches = [p for p in db.get_playlist()
               if p.Attribute == PLAYLIST_ATTRIBUTE and str(p.ID) not in claimed
               and (p.Name or "").strip().lower() == name.lower()]
    return matches[0] if len(matches) == 1 else None


def is_file_path(path):
    return bool(path) and path.startswith("/")


def extension(path):
    return os.path.splitext(path)[1].lower()


def file_type(path):
    """rekordbox's file type number for a path, from pyrekordbox's own table."""
    try:
        from pyrekordbox.masterdb.models import FileType
        return FileType[extension(path).lstrip(".").upper()].value
    except (ImportError, KeyError):
        return None


def plan_relocations(relocations, known, exists=os.path.exists, type_of=file_type):
    """Split relocations into (content, from, to, offset_ms) moves and skipped rows.

    A file rekordbox does not know is nothing to do. A changed format is
    skipped unless it is a measured conversion (offset_ms), since the
    entry's file details and cue timing would no longer match. A target
    that is already its own rekordbox entry is skipped so two entries never
    share one path.
    """
    moves, skipped = [], []
    for row in relocations:
        src, dst = row.get("from"), row.get("to")
        offset = row.get("offset_ms")
        if not is_file_path(src) or not is_file_path(dst) or fold(src) == fold(dst):
            continue
        content = known.get(fold(src))
        if content is None:
            continue
        reason = None
        if extension(src) != extension(dst) and offset is None:
            reason = "format changed"
        elif extension(src) != extension(dst) and type_of(dst) is None:
            reason = "format rekordbox does not take"
        elif fold(dst) in known:
            reason = "already in rekordbox as another track"
        elif not exists(dst):
            reason = "file missing"
        if reason:
            skipped.append({"from": src, "to": dst, "reason": reason})
        else:
            moves.append((content, src, dst, offset))
    return moves, skipped


RELOCATED_FIELDS = ("FolderPath", "OrgFolderPath", "FileNameL")
FILE_FIELDS = ("FileType", "FileSize", "BitRate", "SampleRate", "BitDepth")
# rekordbox counts cue positions in frames of 1/150 s beside the milliseconds.
CUE_FRAMES_PER_MS = 150 / 1000
GRID_TAGS = ("PQTZ", "PQT2")
CUE_TAGS = ("PCOB", "PCO2")


def shift_cue(cue, offset_ms):
    """Moves one cue (and its loop end) later by offset_ms."""
    cue.InMsec = round(cue.InMsec + offset_ms)
    cue.InFrame = round(cue.InMsec * CUE_FRAMES_PER_MS)
    if (cue.OutMsec or -1) > 0:
        cue.OutMsec = round(cue.OutMsec + offset_ms)
        cue.OutFrame = round(cue.OutMsec * CUE_FRAMES_PER_MS)


def shift_grid(anlz_files, offset_ms):
    """Moves every beatgrid in the ANLZ files later by offset_ms. Returns the
    paths changed, so the caller saves exactly those."""
    changed = []
    for path, anlz in anlz_files.items():
        tags = [t for t in anlz.tags if t.type in GRID_TAGS]
        for tag in tags:
            tag.set_times([float(t) + offset_ms / 1000 for t in tag.get_times()])
        if tags:
            changed.append(path)
    return changed


def analysis_has_cues(anlz_files):
    """Older libraries keep cue copies in the ANLZ files; those are not shifted."""
    return any(len(t.content.entries) for a in anlz_files.values() for t in a.tags if t.type in CUE_TAGS)


def audio_fields(path, bit_depths):
    """The converted file's details for its collection entry. Bit depth comes
    from what rekordbox stores for other files of that type (bit_depths)."""
    from mutagen import File
    info = File(path).info
    kind = file_type(path)
    fields = {"FileType": kind, "FileSize": os.path.getsize(path),
              "BitRate": int(getattr(info, "bitrate", 0) // 1000), "SampleRate": int(info.sample_rate)}
    if kind in bit_depths:
        fields["BitDepth"] = bit_depths[kind]
    return fields


def common_bit_depths(contents):
    """Most usual BitDepth per FileType across the collection."""
    counts = {}
    for c in contents:
        if c.FileType and c.BitDepth:
            counts.setdefault(c.FileType, Counter())[c.BitDepth] += 1
    return {kind: tally.most_common(1)[0][0] for kind, tally in counts.items()}


def relocate(db, moves, known, bit_depths=None, details=None):
    """Point each collection entry at its new path in the database only;
    save_analysis() follows once the commit has gone through. A conversion
    also takes the new file's details and shifts its cues. A move that fails
    is put back and reported, without stopping the rest."""
    relocated, skipped = [], []
    for content, src, dst, offset in moves:
        before = {f: getattr(content, f, None) for f in RELOCATED_FIELDS + FILE_FIELDS}
        try:
            if offset is not None and analysis_has_cues(db.read_anlz_files(content.ID)):
                skipped.append({"from": src, "to": dst, "reason": "cues stored in the analysis files"})
                continue
            db.update_content_path(content, dst, save=False, check_path=True, commit=False)
            if offset is not None:
                for field, value in audio_fields(dst, bit_depths or {}).items():
                    setattr(content, field, value)
        except Exception as exc:  # one unreadable file must not block the others
            for field, value in before.items():
                setattr(content, field, value)
            skipped.append({"from": src, "to": dst, "reason": f"could not relocate: {exc}"})
            continue
        if offset is not None:
            for cue in db.get_cue(ContentID=content.ID):
                shift_cue(cue, offset)
        if details is not None:
            details.fill(content, dst, old_path=src)
        known.pop(fold(src), None)
        known[fold(dst)] = content
        relocated.append({"from": src, "to": dst})
    return relocated, skipped


def save_analysis(db, moves, relocated):
    """Writes the new path into each relocated track's ANLZ files. Runs after
    the commit, so a refused commit never leaves them ahead of the database.
    The database row is already right, so a failure here is only a note."""
    done = {fold(r["from"]) for r in relocated}
    notes = []
    for content, src, dst, offset in moves:
        if fold(src) not in done:
            continue
        try:
            db.update_content_path(content, dst, save=True, check_path=False, commit=False)
        except Exception as exc:  # the track still plays and keeps its cues
            notes.append({"from": src, "to": dst, "note": f"analysis files kept the old path: {exc}"})
            continue
        if offset is None:
            continue
        try:
            files = db.read_anlz_files(content.ID)
            for path in shift_grid(files, offset):
                files[path].save(path)
        except Exception as exc:  # cues already moved; re-analysing in rekordbox redraws the grid
            notes.append({"from": src, "to": dst, "note": f"beatgrid not shifted: {exc}"})
    return notes


def stem(path):
    return os.path.splitext(os.path.basename(path))[0]


def is_filename_title(title, path=None):
    """True for a title that is only a filename: empty, this file's stem, or
    a Modulr-style name with a key/BPM block. Titles typed by hand are not."""
    if not title:
        return True
    return (path is not None and title == stem(path)) or strip_decorations(title) != title


class Details:
    """Title and artist from a file's tags, the way a rekordbox import reads
    them, with rekordbox artists looked up or created once per sync."""

    def __init__(self, db, tags=None):
        self.db, self._artists = db, {}
        if tags is None:
            from ..metadata.tags import TagIO
            tags = TagIO()
        self.tags = tags

    def artist(self, name):
        if name not in self._artists:
            from pyrekordbox.masterdb.models import DjmdArtist
            found = self.db.query(DjmdArtist).filter_by(Name=name).first()
            self._artists[name] = found or self.db.add_artist(name)
        return self._artists[name]

    def changes(self, content, path, old_path=None):
        """{"title", "artist"} to set from the file's tags: a missing artist
        and a filename-only title. Empty when the entry is already right."""
        out = {}
        title = (self.tags.read_title(path) or "").strip() or stem(path)
        if is_filename_title(content.Title, old_path or path) and content.Title != title:
            out["title"] = title
        if not content.ArtistID:
            name = (self.tags.read_artist(path) or "").strip()
            if name:
                out["artist"] = name
        return out

    def apply(self, content, changes):
        if "title" in changes:
            content.Title = changes["title"]
        if "artist" in changes:
            content.ArtistID = self.artist(changes["artist"]).ID

    def fill(self, content, path, old_path=None):
        """changes() applied at once, for entries already being written."""
        found = self.changes(content, path, old_path)
        self.apply(content, found)
        return bool(found)


def needs_details(content):
    """Cheap check before any tag is read: no artist, or a stale filename title."""
    path = content.FolderPath
    return not content.ArtistID or (is_filename_title(content.Title) and content.Title != stem(path))


def rekordbox_running():
    """pyrekordbox's own check, the one its commit refuses on."""
    try:
        from pyrekordbox.utils import get_rekordbox_pid
    except ImportError:
        return False
    return bool(get_rekordbox_pid())


def remap(paths, relocated):
    """Base paths as they read after the relocations, so a renamed file is
    not mistaken for a removed one plus an added one."""
    if paths is None or not relocated:
        return paths
    moved = {fold(r["from"]): r["to"] for r in relocated}
    return [moved.get(fold(p), p) for p in paths]


def sync(request, db_path=DEFAULT_DB, backup_dir=BACKUP_DIR, exists=os.path.exists,
         running=rekordbox_running):
    wanted = request.get("playlists") or []
    relocations = request.get("relocations") or []
    if not os.path.exists(db_path):
        return {"error": "rekordbox library not found"}
    # Checked before anything is written, not only at commit time.
    if running():
        return {"error": "rekordbox is open"}
    Database = database_class()
    if Database is None:
        return {"error": "pyrekordbox is not installed; run scripts/setup.sh"}

    db = Database(path=db_path)
    saved = None
    try:
        contents = db.get_content()
        known = {fold(c.FolderPath): c for c in contents if is_file_path(c.FolderPath)}
        moves, skipped = plan_relocations(relocations, known, exists)
        relocated = []
        details = Details(db)
        if moves:
            saved = backup(db_path, backup_dir)
            relocated, failed = relocate(db, moves, known, common_bit_depths(contents), details)
            skipped += failed
        # Entries Modulr added before titles and artists were carried over, and
        # titles left on an old filename, are repaired from the file's tags.
        stale = [(c, details.changes(c, c.FolderPath)) for c in known.values()
                 if needs_details(c) and exists(c.FolderPath)]
        stale = [(c, found) for c, found in stale if found]
        if stale and not saved:
            saved = backup(db_path, backup_dir)
        for content, found in stale:
            details.apply(content, found)
        filled = len(stale)
        results, plans = [], []
        claimed = {str(i["rekordbox_id"]) for i in wanted if i.get("rekordbox_id")}
        for item in wanted:
            name = (item.get("name") or "").strip()
            mine_all = dedupe(item.get("paths") or [])
            # Only files rekordbox has, or can be given, take part in the sync.
            mine = [p for p in mine_all if fold(p) in known or exists(p)]
            missing = [p for p in mine_all if p not in mine]
            base = item.get("base") or {}
            base_paths = remap(base.get("paths"), relocated)

            playlist = db.get_playlist(ID=item["rekordbox_id"]) if item.get("rekordbox_id") else None
            if playlist is None:
                playlist = adopt(db, name, claimed)
            if playlist is not None:
                claimed.add(str(playlist.ID))
            if playlist is None:
                theirs, their_name, other = [], None, []
                final_paths, final_name = mine, name
            else:
                songs = sorted(playlist.Songs, key=lambda s: s.TrackNo)
                theirs = [s.Content.FolderPath for s in songs if is_file_path(s.Content.FolderPath)]
                # Streaming and other non-file entries cannot live in Modulr; they stay in rekordbox.
                other = [s.Content for s in songs if not is_file_path(s.Content.FolderPath)]
                their_name = playlist.Name
                final_paths = merge(base_paths, mine, theirs)
                final_name = merge_name(base.get("name"), name, their_name)

            push = playlist is None or [fold(p) for p in final_paths] != [fold(p) for p in theirs] \
                or final_name != their_name
            pull = [fold(p) for p in final_paths] != [fold(p) for p in mine] or final_name != name
            # An empty playlist is not created in rekordbox until it has a track.
            if playlist is None and not final_paths:
                push = False
            # On a first link rekordbox's list replaces Modulr's, dead entries included.
            if playlist is not None and base_paths is None and theirs:
                missing = []
            results.append({"uid": item.get("uid"), "name": final_name, "paths": final_paths + missing,
                            "pushed": push, "pulled": pull, "missing": missing,
                            "rekordbox_id": str(playlist.ID) if playlist is not None else None})
            plans.append((push, playlist, final_name, final_paths, other))

        if any(p[0] for p in plans) and not saved:
            saved = backup(db_path, backup_dir)
        if any(p[0] for p in plans):
            for result, (push, playlist, final_name, final_paths, other) in zip(results, plans):
                if not push:
                    continue
                if playlist is None:
                    playlist = db.create_playlist(final_name)
                else:
                    if playlist.Name != final_name:
                        db.rename_playlist(playlist, final_name)
                    for song in list(playlist.Songs):
                        db.remove_from_playlist(playlist, song)
                for path in final_paths:
                    content = known.get(fold(path))
                    if content is None:
                        content = db.add_content(path, Title=stem(path))
                        details.fill(content, path)
                        known[fold(path)] = content
                    db.add_to_playlist(playlist, content)
                for content in other:
                    db.add_to_playlist(playlist, content)
                result["rekordbox_id"] = str(playlist.ID)
        notes = []
        if saved:
            db.commit()
            notes = save_analysis(db, moves, relocated)
        out = {"playlists": results, "relocated": relocated, "skipped": skipped, "notes": notes,
               "filled": filled}
        if saved:
            out["backup"] = saved
        return out
    except Exception as exc:  # reported to the UI; any backup stays in place
        out = {"error": str(exc)}
        if saved:
            out["backup"] = saved
        return out
    finally:
        db.close()


def sync_from_file(request_path):
    try:
        with open(request_path, encoding="utf-8") as f:
            request = json.load(f)
    except (OSError, ValueError) as exc:
        print(MARKER + json.dumps({"error": f"bad request file: {exc}"}), flush=True)
        return
    print(MARKER + json.dumps(sync(request)), flush=True)
