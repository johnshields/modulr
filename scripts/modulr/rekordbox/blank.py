"""Sets a drive with no rekordbox export up as rekordbox does on a first
export: an empty exportLibrary.db, export.pdb and exportExt.pdb, holding
rekordbox's standard menu, sort and colour rows and nothing else.
"""
import datetime
import os

from . import devicesql
from .usb import LIBRARY_PATHS, PDB_PATHS

EXT_PDB = "exportExt.pdb"
PDB_TABLES, EXT_TABLES = 20, 9
EXT_TAG_OWNERS = 7
# Volume formats whose export sits in the hidden folder, the second of each pair of paths.
HIDDEN_FORMATS = {"hfs"}
# The rekordbox version whose layout this follows, as it signs a drive.
APP_NAME, APP_VERSION, DB_VERSION = "rekordbox", "70300", "1000"
# rekordbox's menu names sit between these two marks.
NAME_OPEN, NAME_CLOSE = "\ufffa", "\ufffb"
# (id, kind, name)
MENU_ITEMS = (
    (1, 128, "GENRE"), (2, 129, "ARTIST"), (3, 130, "ALBUM"), (4, 131, "TRACK"), (5, 133, "BPM"),
    (6, 134, "RATING"), (7, 135, "YEAR"), (8, 136, "REMIXER"), (9, 137, "LABEL"), (10, 138, "ORIGINAL ARTIST"),
    (11, 139, "KEY"), (12, 141, "CUE"), (13, 142, "COLOR"), (14, 146, "TIME"), (15, 147, "BITRATE"),
    (16, 148, "FILE NAME"), (17, 132, "PLAYLIST"), (18, 152, "HOT CUE BANK"), (19, 149, "HISTORY"),
    (20, 145, "SEARCH"), (21, 150, "COMMENTS"), (22, 140, "DATE ADDED"), (23, 151, "DJ PLAY COUNT"),
    (24, 144, "FOLDER"), (25, 161, "DEFAULT"), (26, 162, "ALPHABET"), (27, 170, "MATCHING"))
# What export.pdb holds for a category that is not shown.
HIDDEN = 1
NO_INFO = 99
# (id, menu item, place in the menu, state in export.pdb, place among the info columns)
CATEGORIES = (
    (1, 1, 0, HIDDEN, NO_INFO), (2, 2, 1, 0, 2), (3, 3, 2, 0, 3), (4, 4, 3, 0, 1), (5, 17, 5, 0, NO_INFO),
    (6, 5, 0, HIDDEN, 5), (7, 6, 0, HIDDEN, NO_INFO), (8, 7, 0, HIDDEN, NO_INFO), (9, 8, 0, HIDDEN, NO_INFO),
    (10, 9, 0, HIDDEN, NO_INFO), (11, 10, 0, HIDDEN, NO_INFO), (12, 11, 4, 0, NO_INFO),
    (15, 13, 0, HIDDEN, NO_INFO), (17, 24, 9, 0, NO_INFO), (18, 20, 7, 0, NO_INFO), (19, 14, 0, HIDDEN, 4),
    (20, 15, 0, HIDDEN, 6), (21, 16, 0, HIDDEN, NO_INFO), (22, 19, 6, 0, NO_INFO), (23, 18, 0, HIDDEN, NO_INFO),
    (26, 27, 8, 2, NO_INFO), (27, 22, 10, 5, NO_INFO))
# (id, menu item, place in the sort menu, none when it is not offered), in the order export.pdb lists them.
SORTS = (
    (6, 1, 0), (7, 21, 0), (8, 14, 0), (9, 8, 0), (10, 9, 0), (11, 10, 0), (13, 15, 0), (15, 13, 0), (16, 23, 0),
    (17, 22, 0), (0, 25, 1), (1, 26, 2), (2, 2, 3), (3, 3, 4), (4, 5, 5), (5, 6, 6), (12, 11, 7))
COLORS = ("Pink", "Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple")
TABLES = {
    "content": (
        "content_id integer primary key, title varchar, titleForSearch varchar, subtitle varchar, bpmx100 "
        "integer, length integer, trackNo integer, discNo integer, artist_id_artist integer, "
        "artist_id_remixer integer, artist_id_originalArtist integer, artist_id_composer integer, "
        "artist_id_lyricist integer, album_id integer, genre_id integer, label_id integer, key_id "
        "integer, color_id integer, image_id integer, djComment varchar, rating integer, releaseYear "
        "integer, releaseDate varchar, dateCreated varchar, dateAdded varchar, path varchar, fileName "
        "varchar, fileSize integer, fileType integer, bitrate integer, bitDepth integer, samplingRate "
        "integer, isrc varchar, djPlayCount integer, isHotCueAutoLoadOn integer, isKuvoDeliverStatusOn "
        "integer, kuvoDeliveryComment varchar, masterDbId integer, masterContentId integer, "
        "analysisDataFilePath varchar, analysedBits integer, contentLink integer, hasModified integer, "
        "cueUpdateCount integer, analysisDataUpdateCount integer, informationUpdateCount integer"),
    "genre": "genre_id integer primary key, name varchar",
    "artist": "artist_id integer primary key, name varchar, nameForSearch varchar",
    "album": (
        "album_id integer primary key, name varchar, artist_id integer, image_id integer, isComplation "
        "integer, nameForSearch varchar"),
    "label": "label_id integer primary key, name varchar",
    "key": "key_id integer primary key, name varchar",
    "color": "color_id integer primary key, name varchar",
    "playlist": (
        "playlist_id integer primary key, sequenceNo integer, name varchar, image_id integer, attribute "
        "integer, playlist_id_parent integer"),
    "playlist_content": "playlist_id integer, content_id integer, sequenceNo integer",
    "hotCueBankList": (
        "hotCueBankList_id integer primary key, sequenceNo integer, name varchar, image_id integer, "
        "attribute integer, hotCueBankList_id_parent integer"),
    "hotCueBankList_cue": "hotCueBankList_id integer, cue_id integer, sequenceNo integer",
    "history": (
        "history_id integer primary key, sequenceNo integer, name varchar, attribute integer, "
        "history_id_parent integer"),
    "history_content": "history_id integer, content_id integer, sequenceNo integer",
    "image": "image_id integer primary key, path varchar",
    "cue": (
        "cue_id integer primary key, content_id integer, kind integer, colorTableIndex integer, "
        "cueComment varchar, isActiveLoop integer, beatLoopNumerator integer, beatLoopDenominator "
        "integer, inUsec integer, outUsec integer, in150FramePerSec integer, out150FramePerSec integer, "
        "inMpegFrameNumber integer, outMpegFrameNumber integer, inMpegAbs integer, outMpegAbs integer, "
        "inDecodingStartFramePosition integer, outDecodingStartFramePosition integer, inFileOffsetInBlock "
        "integer, OutFileOffsetInBlock integer, inNumberOfSampleInBlock integer, outNumberOfSampleInBlock "
        "integer"),
    "menuItem": "menuItem_id integer primary key, kind integer, name varchar",
    "category": "category_id integer primary key, menuItem_id integer, sequenceNo integer, isVisible integer",
    "sort": (
        "sort_id integer primary key, menuItem_id integer, sequenceNo integer, isVisible integer, "
        "isSelectedAsSubColumn integer"),
    "property": (
        "deviceName varchar, dbVersion varchar, numberOfContents integer, createdDate varchar, "
        "backGroundColorType integer, myTagMasterDBID integer, appName varchar, appVersion varchar"),
    "recommendedLike": "content_id_1 integer, content_id_2 integer, rating integer, createdDate integer",
    "myTag": (
        "myTag_id integer primary key, sequenceNo integer, name varchar, attribute integer, "
        "myTag_id_parent integer"),
    "myTag_content": "myTag_id integer, content_id integer",
}
INDEXES = {
    "index_playlist_content_playlist_id": "playlist_content(playlist_id)",
    "index_myTag_content_myTag_id": "myTag_content(myTag_id)",
    "index_myTag_content_content_id": "myTag_content(content_id)",
    "index_hotCueBankList_cue_hotCueBankList_id": "hotCueBankList_cue(hotCueBankList_id)",
}


class Unprepared(Exception):
    """The drive could not be set up; the message says why."""


def menu_name(name):
    return NAME_OPEN + name + NAME_CLOSE


def export_pdb(name, day):
    numbered = list(enumerate(COLORS, 1))
    return devicesql.new_file(range(PDB_TABLES), [
        (devicesql.PROPERTIES, [devicesql.property_row(name, DB_VERSION, day)]),
        (devicesql.COLORS, [devicesql.color_row(ident, color) for ident, color in numbered]),
        (devicesql.COLUMNS, [devicesql.column_row(ident, kind, menu_name(item)) for ident, kind, item in MENU_ITEMS]),
        (devicesql.CATEGORIES, [devicesql.category_row(*category) for category in CATEGORIES]),
        (devicesql.SORTS, [devicesql.sort_row(*sort) for sort in SORTS])])


def ext_pdb(tags_id):
    return devicesql.new_file(range(EXT_TABLES), [(EXT_TAG_OWNERS, [devicesql.tag_owner_row(tags_id)])])


def sqlite_for(unlock):
    """(the sqlite module, the key of a rekordbox library); no key when `unlock` is off."""
    if not unlock:
        import sqlite3
        return sqlite3, None
    from pyrekordbox.onelibrary.database import BLOB, deobfuscate, sqlite3
    return sqlite3, deobfuscate(BLOB)


def new_library(sqlite, key, path, name, day, tags_id):
    db = sqlite.connect(path)
    try:
        if key:
            db.execute(f"PRAGMA key = '{key}'")
        db.execute("PRAGMA journal_mode = wal")
        for table, columns in TABLES.items():
            db.execute(f"CREATE TABLE {table}({columns})")
        for index, target in INDEXES.items():
            db.execute(f"CREATE INDEX {index} on {target}")
        db.executemany("INSERT INTO menuItem VALUES (?, ?, ?)",
                       [(ident, kind, menu_name(item)) for ident, kind, item in MENU_ITEMS])
        db.executemany("INSERT INTO category VALUES (?, ?, ?, ?)",
                       [(ident, menu, place, int(state != HIDDEN)) for ident, menu, place, state, _ in CATEGORIES])
        db.executemany("INSERT INTO sort VALUES (?, ?, ?, ?, 0)",
                       [(ident, menu, place, int(place > 0)) for ident, menu, place in sorted(SORTS)])
        db.executemany("INSERT INTO color VALUES (?, ?)", list(enumerate(COLORS, 1)))
        db.execute("INSERT INTO property VALUES (?, ?, 0, ?, 0, ?, ?, ?)",
                   (name, DB_VERSION, day, tags_id, APP_NAME, APP_VERSION))
        db.commit()
    finally:
        db.close()


def setup(drive, volume_format, tags_id=0, unlock=True, today=None):
    """Creates the three files on `drive` and returns the library's path.
    `tags_id` is the id rekordbox keeps for its My Tags, none when there is no rekordbox."""
    hidden = 1 if volume_format in HIDDEN_FORMATS else 0
    library, pdb = (os.path.join(drive, paths[hidden]) for paths in (LIBRARY_PATHS, PDB_PATHS))
    ext = os.path.join(os.path.dirname(pdb), EXT_PDB)
    name = os.path.basename(os.path.normpath(drive))
    day = (today or datetime.date.today()).strftime(devicesql.DATE)
    sqlite, key = sqlite_for(unlock)
    try:
        os.makedirs(os.path.dirname(library), exist_ok=True)
        for path, data in ((pdb, export_pdb(name, day)), (ext, ext_pdb(tags_id))):
            with open(path, "wb") as f:
                f.write(data)
        new_library(sqlite, key, library, name, day, tags_id)
    except (OSError, sqlite.Error) as exc:
        for path in (pdb, ext, library):
            if os.path.exists(path):
                os.remove(path)
        raise Unprepared(str(exc)) from exc
    return library
