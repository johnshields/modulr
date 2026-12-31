"""Two-way sync of Modulr playlists with rekordbox; the only code that writes to it.

Reads a JSON request file, prints one REKORDBOX_SYNC line for RekordboxSync.swift.
Relocations run first so entries keep cues and slots; playlists then merge
against `base`, what both sides held last time, so edits on either side survive.
Playlists deleted on one side are deleted on the other, and the order of
playlists and folders merges the same way as their tracks. Tag edits and
trashed files follow. Cues set or cleared in Modulr are written last, onto
entries rekordbox has, then the beat grids edited in Modulr, into those
entries' analysis files.
Nothing is written while rekordbox runs or when it already matches.
"""
import os
import unicodedata

from ..logger import emit, load_request
from ..metadata.naming import EDITION_WORDS, drop_trailing, strip_decorations
from . import cues, grids
from .backup import BACKUP_DIR, backup
from .reader import DEFAULT_DB, PLAYLIST_ATTRIBUTE, SHARE_DIR, database_class, fold, folder_names
from .relocate import common_bit_depths, is_file_path, plan_relocations, relocate, remap, save_analysis

MARKER = "REKORDBOX_SYNC: "
FOLDER_ATTRIBUTE = 1
TOP_LEVEL = "root"
YEAR_DIGITS = 4
FOLDER, PLAYLIST = "f", "p"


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
        self.db, self._artists, self._genres, self._albums = db, {}, {}, {}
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

    def album(self, name):
        if name not in self._albums:
            from pyrekordbox.masterdb.models import DjmdAlbum
            found = self.db.query(DjmdAlbum).filter_by(Name=name).first()
            self._albums[name] = found or self.db.add_album(name)
        return self._albums[name]

    @staticmethod
    def year(text):
        digits = str(text or "").strip()[:YEAR_DIGITS]
        return int(digits) if len(digits) == YEAR_DIGITS and digits.isdigit() else None

    def edited(self, content, edit):
        """The fields of a tag edit made in Modulr that differ from rekordbox's."""
        out = {}
        title, artist = self.nfc(edit.get("title") or ""), self.nfc(edit.get("artist") or "")
        album, genre = self.nfc(edit.get("album") or ""), self.nfc(edit.get("genre") or "")
        year = self.year(edit.get("year"))
        if title and title != content.Title:
            out["title"] = title
        if artist and artist != self.artist_name(content):
            out["artist"] = artist
        if album and album != self.album_name(content):
            out["album"] = album
        if genre and genre != self.genre_name(content):
            out["genre"] = genre
        if year and year != content.ReleaseYear:
            out["year"] = year
        return out

    @staticmethod
    def album_name(content):
        album = getattr(content, "Album", None)
        return (album.Name or "").strip() if album is not None and content.AlbumID else ""

    def changes(self, content, path, old_path=None):
        """{"title", "artist", "genre", "album", "year"} to set from the file's
        tags: a missing or edition-tailed artist, a filename-only title and
        whichever of the rest rekordbox lacks. Empty when right."""
        out = {}
        title = self.nfc(self.tags.read_title(path) or "") or stem(path)
        if is_filename_title(content.Title, old_path or path) and content.Title != title:
            out["title"] = title
        if not self.genre_name(content):
            genre = self.nfc(self.tags.read_frame(path, "genre") or "")
            if genre:
                out["genre"] = genre
        if not getattr(content, "AlbumID", None):
            album = self.nfc(self.tags.read_frame(path, "album") or "")
            if album:
                out["album"] = album
        if not getattr(content, "ReleaseYear", None):
            year = self.year(self.tags.read_frame(path, "year"))
            if year:
                out["year"] = year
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
        if "album" in changes:
            content.AlbumID = self.album(changes["album"]).ID
        if "year" in changes:
            content.ReleaseYear = changes["year"]

    def fill(self, content, path, old_path=None):
        """changes() applied at once, for entries already being written."""
        found = self.changes(content, path, old_path)
        self.apply(content, found)
        return bool(found)


def folder_at(db, names, create=True):
    """The folder at a path of names, None for the top level or, with
    create off, for a path rekordbox does not have."""
    parent = None
    for name in names:
        found = next((p for p in db.get_playlist(ParentID=parent.ID if parent else TOP_LEVEL)
                      if p.Attribute == FOLDER_ATTRIBUTE and (p.Name or "").strip().lower() == name.lower()), None)
        if found is None and not create:
            return None
        parent = found or db.create_playlist_folder(name, parent=parent)
    return parent


def missing_folders(db, paths):
    return [names for names in paths or [] if names and folder_at(db, names, create=False) is None]


def changed_since(base_name, base_paths, name, paths):
    return (base_name or "") != name or [fold(p) for p in base_paths or []] != [fold(p) for p in paths]


def forget(db, content):
    """Removes a track from rekordbox: its playlist slots, its cues and every other row kept for it."""
    from pyrekordbox.masterdb import models
    for song in list(db.get_playlist_songs(ContentID=content.ID)):
        db.remove_from_playlist(song.PlaylistID, song)
    for table in models.Base.__subclasses__():
        if "ContentID" in table.__table__.columns:
            for held in list(db.query(table).filter_by(ContentID=content.ID)):
                db.delete(held)
    db.delete(content)


def order_key(item):
    kind, value = item[0], str(item[1])
    return (kind, value.strip().lower() if kind == FOLDER else value)


def merge_order(base, mine, theirs, hand):
    """One level's order. With no base, an order set by hand in Modulr leads
    and rekordbox's leads otherwise; after that the side that changed leads,
    Modulr when both did. Items only the other side lists follow."""
    if base is None:
        lead, rest = (mine, theirs) if hand or not theirs else (theirs, mine)
    elif [order_key(i) for i in mine] == [order_key(i) for i in base]:
        lead, rest = theirs, mine
    else:
        lead, rest = mine, theirs
    seen = {order_key(i) for i in lead}
    return list(lead) + [i for i in rest if order_key(i) not in seen]


def level_rows(db, parent):
    return sorted(db.get_playlist(ParentID=parent.ID if parent else TOP_LEVEL), key=lambda p: p.Seq or 0)


def row_item(row, uids):
    if row.Attribute == FOLDER_ATTRIBUTE:
        return [FOLDER, row.Name or ""]
    uid = uids.get(str(row.ID))
    return [PLAYLIST, uid] if uid else None


def arrange(db, rows, items, final):
    """Puts the rows Modulr knows into `final` order, in the slots those rows
    already hold, so playlists only rekordbox has keep their place."""
    rank = {order_key(i): n for n, i in enumerate(final)}
    slots = [n for n, item in enumerate(items) if item is not None and order_key(item) in rank]
    ranked = sorted(slots, key=lambda n: rank[order_key(items[n])])
    target = list(rows)
    for slot, source in zip(slots, ranked):
        target[slot] = rows[source]
    for seq, row in enumerate(target, start=1):
        if row.Seq != seq:
            db.move_playlist(row, seq=seq)


def plan_order(db, levels, uids):
    """[(rows, items, final, result)] for the levels rekordbox has; result
    is what Modulr is told, with "pulled" when its own order must change."""
    plans = []
    for level in levels or []:
        names = level.get("folder") or []
        parent = folder_at(db, names, create=False)
        if names and parent is None:
            continue
        mine = [list(i) for i in level.get("items") or []]
        rows = level_rows(db, parent)
        items = [row_item(r, uids) for r in rows]
        held = {order_key(i) for i in mine}
        theirs = [i for i in items if i is not None and order_key(i) in held]
        final = merge_order(level.get("base"), mine, theirs, bool(level.get("hand")))
        keys = [order_key(i) for i in final]
        there = {order_key(i) for i in theirs}
        push = [k for k in keys if k in there] != [order_key(i) for i in theirs]
        result = {"folder": names, "items": final, "pulled": keys != [order_key(i) for i in mine]}
        plans.append((rows if push else None, items, final, result))
    return plans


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


def drop_emptied(db, folder_ids, kept=()):
    waiting = list(folder_ids)
    while waiting:
        folder = db.get_playlist(ID=waiting.pop())
        if folder is None or folder.Attribute != FOLDER_ATTRIBUTE or db.get_playlist(ParentID=folder.ID).count():
            continue
        if str(folder.ID) in kept:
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


def library_id(db):
    """rekordbox's own id for the library, so a different or reset library is never read as deletions."""
    found = db.get_property().first()
    return str(found.DBID) if found is not None and found.DBID else None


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
        removed = []
        for path in request.get("removed") or []:
            content = known.get(fold(path))
            # A file put back from the Trash keeps its entry.
            if content is None or exists(path):
                continue
            saved = saved or backup(db_path, backup_dir)
            forget(db, content)
            del known[fold(path)]
            removed.append(path)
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
        tagged = []
        for edit in request.get("tags") or []:
            content = known.get(fold(edit.get("path") or ""))
            found = details.edited(content, edit) if content is not None else {}
            if not found:
                continue
            saved = saved or backup(db_path, backup_dir)
            details.apply(content, found)
            tagged.append(edit["path"])
        # Genres flow both ways, only into a side that has none.
        genres_in, genres_out = details.genre_plan(list(known.values()), exists)
        if genres_in and not saved:
            saved = backup(db_path, backup_dir)
        for content, name in genres_in:
            content.GenreID = details.genre(name).ID
        results, plans, emptied, gone = [], [], [], []
        claimed = {str(i["rekordbox_id"]) for i in wanted if i.get("rekordbox_id")}
        for ident in request.get("deleted") or []:
            playlist = db.get_playlist(ID=str(ident))
            if playlist is None or playlist.Attribute != PLAYLIST_ATTRIBUTE or str(playlist.ID) in claimed:
                continue
            saved = saved or backup(db_path, backup_dir)
            emptied.append(playlist.ParentID)
            db.delete_playlist(playlist)
        library = library_id(db)
        same_library = library is not None and request.get("library") == library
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
            # Deleted in rekordbox since the last sync, and not edited in Modulr since.
            if playlist is None and item.get("rekordbox_id") and same_library and item.get("base") \
                    and not changed_since(base.get("name"), base_paths, name, mine):
                gone.append(item.get("uid"))
                continue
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
        folders = request.get("folders") or []
        absent = missing_folders(db, folders)
        if absent:
            saved = saved or backup(db_path, backup_dir)
        for names in absent:
            folder_at(db, names)
        kept = {str(f.ID) for f in (folder_at(db, names, create=False) for names in folders if names) if f is not None}
        for names in request.get("folders_base") or []:
            left = folder_at(db, names, create=False) if names and names not in folders else None
            if left is not None:
                emptied.append(left.ID)
        drop_emptied(db, emptied, kept)
        uids = {r["rekordbox_id"]: r["uid"] for r in results if r.get("rekordbox_id")}
        order_plans = plan_order(db, request.get("order"), uids)
        if any(rows is not None for rows, _, _, _ in order_plans):
            saved = saved or backup(db_path, backup_dir)
        for rows, items, final, _ in order_plans:
            if rows is not None:
                arrange(db, rows, items, final)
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
        grids_written, grid_notes = grids.write(grid_jobs, share_dir, backup_dir)
        # File tags change only after rekordbox's own write has gone through.
        for path, name in genres_out:
            details.tags.set_tag(path, "genre", name)
        out = {"playlists": results, "relocated": relocated, "skipped": skipped, "notes": notes,
               "filled": filled, "genres": {"to_rekordbox": len(genres_in), "to_files": len(genres_out)},
               "gone": gone, "removed": removed, "tagged": tagged, "library": library,
               "order": [result for _, _, _, result in order_plans],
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
    request = load_request(request_path, MARKER)
    if request is not None:
        emit(MARKER, sync(request))
