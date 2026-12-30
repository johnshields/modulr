"""Two-way sync of Modulr playlists with rekordbox; the only code that writes to it.

Reads a JSON request file, prints one REKORDBOX_SYNC line for RekordboxSync.swift.
Relocations run first so entries keep cues and slots; playlists then merge
against `base`, what both sides held last time, so edits on either side survive.
Cues set or cleared in Modulr are written last, onto entries rekordbox has,
then the beat grids edited in Modulr, into those entries' analysis files.
Nothing is written while rekordbox runs or when it already matches.
"""
import json
import os
import unicodedata

from ..metadata.naming import EDITION_WORDS, drop_trailing, strip_decorations
from . import cues, grids
from .backup import BACKUP_DIR, backup
from .reader import DEFAULT_DB, PLAYLIST_ATTRIBUTE, SHARE_DIR, database_class, fold, folder_names
from .relocate import common_bit_depths, is_file_path, plan_relocations, relocate, remap, save_analysis

MARKER = "REKORDBOX_SYNC: "
FOLDER_ATTRIBUTE = 1
TOP_LEVEL = "root"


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


def adopt(db, name, claimed):
    """An unlinked Modulr playlist takes over the one rekordbox playlist of
    the same name, if there is exactly one and no other playlist claims it."""
    matches = [p for p in db.get_playlist()
               if p.Attribute == PLAYLIST_ATTRIBUTE and str(p.ID) not in claimed
               and (p.Name or "").strip().lower() == name.lower()]
    return matches[0] if len(matches) == 1 else None


def stem(path):
    return os.path.splitext(os.path.basename(path))[0]


def is_filename_title(title, path=None):
    """True for a title that is only a filename: empty, this file's stem, or
    a Modulr-style name with a key/BPM block. Titles typed by hand are not."""
    if not title:
        return True
    return (path is not None and title == stem(path)) or strip_decorations(title) != title


class Details:
    """Title, artist and genre from a file's tags, as a rekordbox import reads
    the file; each artist and genre is looked up or created once per sync."""

    def __init__(self, db, tags=None):
        self.db, self._artists, self._genres = db, {}, {}
        if tags is None:
            from ..metadata.tags import TagIO
            tags = TagIO()
        self.tags = tags

    @staticmethod
    def needed(content):
        """Cheap check before any tag is read: no artist, an artist ending in an
        edition word ("HAAi Extended"), or a stale filename title."""
        path = content.FolderPath
        return (not content.ArtistID or Details.edition_tailed(Details.artist_name(content))
                or (is_filename_title(content.Title) and content.Title != stem(path)))

    @staticmethod
    def nfc(text):
        """Tags may spell "ö" as o plus a combining mark; rekordbox uses one character."""
        return unicodedata.normalize("NFC", text).strip()

    @staticmethod
    def artist_name(content):
        artist = getattr(content, "Artist", None)
        return (artist.Name or "").strip() if artist is not None else ""

    @staticmethod
    def without_edition(name):
        """The artist without a trailing edition word an old remix parse added."""
        return " ".join(drop_trailing(name.split(), EDITION_WORDS, keep=1))

    @staticmethod
    def edition_tailed(name):
        return Details.without_edition(name) != name

    def artist(self, name):
        if name not in self._artists:
            from pyrekordbox.masterdb.models import DjmdArtist
            found = self.db.query(DjmdArtist).filter_by(Name=name).first()
            self._artists[name] = found or self.db.add_artist(name)
        return self._artists[name]

    def genre(self, name):
        if name not in self._genres:
            from pyrekordbox.masterdb.models import DjmdGenre
            found = self.db.query(DjmdGenre).filter_by(Name=name).first()
            self._genres[name] = found or self.db.add_genre(name)
        return self._genres[name]

    @staticmethod
    def genre_name(content):
        genre = getattr(content, "Genre", None)
        return (genre.Name or "").strip() if genre is not None and content.GenreID else ""

    def genre_plan(self, contents, exists=os.path.exists):
        """Genres to copy where one side is empty: (to_rekordbox, to_files).
        to_rekordbox is [(content, name)], to_files is [(path, name)]. A genre
        set on both sides is never touched."""
        to_rekordbox, to_files = [], []
        for content in contents:
            path = content.FolderPath
            if not exists(path):
                continue
            in_file = self.nfc(self.tags.read_frame(path, "genre") or "")
            in_rekordbox = self.genre_name(content)
            if in_file and not in_rekordbox:
                to_rekordbox.append((content, in_file))
            elif in_rekordbox and not in_file:
                to_files.append((path, in_rekordbox))
        return to_rekordbox, to_files

    def changes(self, content, path, old_path=None):
        """{"title", "artist"} to set from the file's tags: a missing or
        edition-tailed artist and a filename-only title. Empty when right."""
        out = {}
        title = self.nfc(self.tags.read_title(path) or "") or stem(path)
        if is_filename_title(content.Title, old_path or path) and content.Title != title:
            out["title"] = title
        if not self.genre_name(content):
            genre = self.nfc(self.tags.read_frame(path, "genre") or "")
            if genre:
                out["genre"] = genre
        current = self.artist_name(content)
        if not content.ArtistID or self.edition_tailed(current):
            name = self.nfc(self.tags.read_artist(path) or "")
            if name and (not content.ArtistID or self.nfc(self.without_edition(current)) == name):
                out["artist"] = name
        return out

    def apply(self, content, changes):
        if "title" in changes:
            content.Title = changes["title"]
        if "artist" in changes:
            content.ArtistID = self.artist(changes["artist"]).ID
        if "genre" in changes:
            content.GenreID = self.genre(changes["genre"]).ID

    def fill(self, content, path, old_path=None):
        """changes() applied at once, for entries already being written."""
        found = self.changes(content, path, old_path)
        self.apply(content, found)
        return bool(found)


def folder_at(db, names):
    parent = None
    for name in names:
        found = next((p for p in db.get_playlist(ParentID=parent.ID if parent else TOP_LEVEL)
                      if p.Attribute == FOLDER_ATTRIBUTE and (p.Name or "").strip().lower() == name.lower()), None)
        parent = found or db.create_playlist_folder(name, parent=parent)
    return parent


def move_to(db, playlist, folder):
    # pyrekordbox's move_playlist cannot move a playlist to the top level.
    if folder is not None:
        db.move_playlist(playlist, parent=folder)
        return
    left, old_seq = playlist.ParentID, playlist.Seq
    last = db.get_playlist(ParentID=TOP_LEVEL).count()
    playlist.ParentID = TOP_LEVEL
    playlist.Seq = last + 1
    for other in db.get_playlist(ParentID=left):
        if other.Seq > old_seq:
            other.Seq -= 1


def drop_emptied(db, folder_ids):
    waiting = list(folder_ids)
    while waiting:
        folder = db.get_playlist(ID=waiting.pop())
        if folder is None or folder.Attribute != FOLDER_ATTRIBUTE or db.get_playlist(ParentID=folder.ID).count():
            continue
        waiting.append(folder.ParentID)
        db.delete_playlist(folder)


def rekordbox_running():
    """pyrekordbox's own check, the one its commit refuses on."""
    try:
        from pyrekordbox.utils import get_rekordbox_pid
    except ImportError:
        return False
    return bool(get_rekordbox_pid())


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
                 if Details.needed(c) and exists(c.FolderPath)]
        stale = [(c, found) for c, found in stale if found]
        if stale and not saved:
            saved = backup(db_path, backup_dir)
        for content, found in stale:
            details.apply(content, found)
        filled = len(stale)
        # Genres flow both ways, only into a side that has none.
        genres_in, genres_out = details.genre_plan(list(known.values()), exists)
        if genres_in and not saved:
            saved = backup(db_path, backup_dir)
        for content, name in genres_in:
            content.GenreID = details.genre(name).ID
        results, plans = [], []
        claimed = {str(i["rekordbox_id"]) for i in wanted if i.get("rekordbox_id")}
        by_id = {str(p.ID): p for p in db.get_playlist()} if wanted else {}
        for item in wanted:
            name = (item.get("name") or "").strip()
            mine_all = dedupe(item.get("paths") or [])
            # Only files rekordbox has, or can be given, take part in the sync.
            mine = [p for p in mine_all if fold(p) in known or exists(p)]
            missing = [p for p in mine_all if p not in mine]
            base = item.get("base") or {}
            base_paths = remap(base.get("paths"), relocated)
            folder = item.get("folder") or []

            playlist = db.get_playlist(ID=item["rekordbox_id"]) if item.get("rekordbox_id") else None
            if playlist is None:
                playlist = adopt(db, name, claimed)
            if playlist is not None:
                claimed.add(str(playlist.ID))
            if playlist is None:
                theirs, their_name, their_folder, other = [], None, None, []
                final_paths, final_name, final_folder = mine, name, folder
            else:
                songs = sorted(playlist.Songs, key=lambda s: s.TrackNo)
                theirs = [s.Content.FolderPath for s in songs if is_file_path(s.Content.FolderPath)]
                # Streaming and other non-file entries cannot live in Modulr, so those entries stay in rekordbox.
                other = [s.Content for s in songs if not is_file_path(s.Content.FolderPath)]
                their_name = playlist.Name
                final_paths = merge(base_paths, mine, theirs)
                final_name = merge_name(base.get("name"), name, their_name)
                their_folder = folder_names(playlist, by_id)
                final_folder = merge_name(base.get("folder"), folder, their_folder)

            push = playlist is None or [fold(p) for p in final_paths] != [fold(p) for p in theirs] \
                or final_name != their_name or final_folder != their_folder
            pull = [fold(p) for p in final_paths] != [fold(p) for p in mine] or final_name != name \
                or final_folder != folder
            # An empty playlist is not created in rekordbox until it has a track.
            if playlist is None and not final_paths:
                push = False
            # On a first link rekordbox's list replaces Modulr's, dead entries included.
            if playlist is not None and base_paths is None and theirs:
                missing = []
            results.append({"uid": item.get("uid"), "name": final_name, "folder": final_folder,
                            "paths": final_paths + missing,
                            "pushed": push, "pulled": pull, "missing": missing,
                            "rekordbox_id": str(playlist.ID) if playlist is not None else None})
            plans.append((push, playlist, final_name, final_paths, other, final_folder, their_folder))

        if any(p[0] for p in plans) and not saved:
            saved = backup(db_path, backup_dir)
        if any(p[0] for p in plans):
            emptied = []
            for result, (push, playlist, final_name, final_paths, other, final_folder, their_folder) \
                    in zip(results, plans):
                if not push:
                    continue
                if playlist is None:
                    playlist = db.create_playlist(final_name, parent=folder_at(db, final_folder))
                else:
                    if final_folder != their_folder:
                        emptied.append(playlist.ParentID)
                        move_to(db, playlist, folder_at(db, final_folder))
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
            drop_emptied(db, emptied)
        cue_jobs, cues_waiting = cues.plan(request.get("cues"), known, fold)
        if any(to_set or to_clear for _, _, to_set, to_clear in cue_jobs) and not saved:
            saved = backup(db_path, backup_dir)
        cues_written = cues.apply(db, cue_jobs)
        share_dir = os.path.join(os.path.dirname(db_path), SHARE_DIR)
        grid_jobs, grids_waiting = grids.plan(request.get("grids"), known, fold, share_dir)
        retimed = grids.retimed(grid_jobs)
        if retimed and not saved:
            saved = backup(db_path, backup_dir)
        for content, tempo in retimed:
            content.BPM = tempo
        notes = []
        if saved:
            db.commit()
            notes = save_analysis(db, moves, relocated)
        # After the relocations' own grid shifts, so a converted file's edited grid is not moved twice.
        grids_written, grid_notes = grids.write(grid_jobs, share_dir, backup_dir)
        # File tags change only after rekordbox's own write has gone through.
        for path, name in genres_out:
            details.tags.set_tag(path, "genre", name)
        out = {"playlists": results, "relocated": relocated, "skipped": skipped, "notes": notes,
               "filled": filled, "genres": {"to_rekordbox": len(genres_in), "to_files": len(genres_out)},
               "cues": {"written": cues_written, "waiting": cues_waiting},
               "grids": {"written": grids_written, "waiting": grids_waiting, "notes": grid_notes}}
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
