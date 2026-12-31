"""Tests for modulr.rekordbox.blank: a drive with no export, set up in a temporary folder.
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox_blank
"""
import datetime
import os
import sqlite3
import struct
import sys
import tempfile
import unittest
import wave

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox import blank, devicesql
from modulr.rekordbox.export import LIBRARY_ID, SYNC_CORE, TAGS_ID, export
from modulr.rekordbox.usb import PAGE_FLAGS_AT, parse, read_export, rows, table_at, text

from tests.test_rekordbox_export import FakeTags

try:
    from pyrekordbox.onelibrary import OneLibrary, models
except ImportError:
    OneLibrary = None

DAY = datetime.date(2026, 5, 2)
PAGE = devicesql.PAGE_LEN


def pointer(data, table):
    return struct.unpack_from("<4I", data, table_at(data, table))


class NewFileTests(unittest.TestCase):
    def setUp(self):
        self.pdb = blank.export_pdb("DECKS", "2026-05-02")

    def test_the_file_is_laid_out_as_rekordbox_lays_a_new_drive_out(self):
        self.assertEqual(struct.unpack_from("<7I", self.pdb), (0, PAGE, 20, 46, 5, 6, 0))
        self.assertEqual(len(self.pdb), 45 * PAGE)
        self.assertEqual(pointer(self.pdb, 9), (9, 20, 19, 19))
        self.assertEqual(pointer(self.pdb, devicesql.PROPERTIES), (19, 41, 39, 40))
        self.assertEqual(pointer(self.pdb, devicesql.COLORS), (6, 42, 13, 14))
        self.assertEqual(pointer(self.pdb, devicesql.SORTS), (18, 45, 37, 38))

    def test_an_index_page_matches_rekordbox_byte_for_byte(self):
        page = self.pdb[13 * PAGE:14 * PAGE]
        self.assertEqual(page[:0x40].hex(), "000000000d000000060000000e000000" "01000000000000000000006400000000"
                                            "ff1fff1fec0300000d0000000e000000" "ffffff03000000000000ff1ff8ffff1f")
        self.assertEqual(page[-24:].hex(), "f8ffff1f" + "00" * 20)
        self.assertEqual(self.pdb[19 * PAGE + 0x2C:19 * PAGE + 0x34].hex(), "ffffff03ffffff03")

    def test_the_color_page_matches_rekordbox_byte_for_byte(self):
        page = self.pdb[14 * PAGE:15 * PAGE]
        self.assertEqual(page[:0x28].hex(), "000000000e000000060000002a000000" "0200000000000000080001" "24"
                                            "480f7c00" "0800000000000000")
        self.assertEqual(page[0x28:0x44].hex(), "00000000010100000b50696e6b000000" "000000000202000009526564")
        self.assertEqual(page[-20:].hex(), "6c005c004c003c002c001c0010000000ff00ff00")

    def test_the_standard_rows_are_the_ones_rekordbox_writes(self):
        def held(table, size):
            return [self.pdb[row:row + size].hex() for row in rows(self.pdb, table)]

        self.assertEqual(held(devicesql.COLUMNS, 24)[0], "0100800090120000faff470045004e0052004500fbff0000")
        self.assertEqual(len(held(devicesql.COLUMNS, 4)), 27)
        categories = held(devicesql.CATEGORIES, 8)
        self.assertEqual((len(categories), categories[0], categories[3], categories[-1]),
                         (22, "0100010063010000", "0400040001000300", "16001b0063050a00"))
        sorts = held(devicesql.SORTS, 8)
        self.assertEqual((len(sorts), sorts[0], sorts[10], sorts[-1]),
                         (17, "0100060001000000", "1900000000010000", "0b000c0000070000"))
        self.assertEqual(held(devicesql.PROPERTIES, 40), [
            "800200000000000000000000" "17323032362d30352d3032" "191e" "0b31303030" "0d4445434b53" + "00" * 4])

    def test_the_tag_file_holds_the_id_of_rekordboxs_tags(self):
        ext = blank.ext_pdb(281239013)
        self.assertEqual(struct.unpack_from("<7I", ext), (0, PAGE, 9, 20, 5, 2, 0))
        self.assertEqual(len(ext), 19 * PAGE)
        self.assertEqual(pointer(ext, blank.EXT_TAG_OWNERS), (7, 19, 15, 16))
        row, = rows(ext, blank.EXT_TAG_OWNERS)
        self.assertEqual(ext[row:row + 60].hex(), "0007" + "00" * 22 + "e55dc310" "03" "2223242526" "0303030303"
                                                  + "00" * 21)

    def test_a_table_filled_later_names_its_first_page_in_its_index(self):
        pdb = devicesql.Pdb(self.pdb)
        pdb.add(devicesql.GENRES, devicesql.named_row("Techno", 1))
        out = pdb.sealed()
        _, _, index, first = pointer(out, devicesql.GENRES)
        self.assertEqual(struct.unpack_from("<I", out, index * PAGE + devicesql.INDEX_FIRST_AT)[0], first)
        self.assertEqual(out[index * PAGE + PAGE_FLAGS_AT], devicesql.INDEX_FLAGS)
        self.assertEqual([text(out, row + 4) for row in rows(out, devicesql.GENRES)], ["Techno"])


@unittest.skipIf(OneLibrary is None, "pyrekordbox is not installed")
class SetupTests(unittest.TestCase):
    def setUp(self):
        self.work = tempfile.TemporaryDirectory()
        self.addCleanup(self.work.cleanup)
        self.drive = os.path.join(self.work.name, "DECKS")
        os.makedirs(self.drive)

    def audio(self, name):
        path = os.path.join(self.work.name, name)
        with wave.open(path, "wb") as f:
            f.setnchannels(2)
            f.setsampwidth(2)
            f.setframerate(44100)
            f.writeframes(b"\0" * 44100 * 4)
        return path

    def run_export(self, paths, **request):
        playlist = {"name": "Warm Up", "folder": [], "tracks": [{"path": p, "bpm": 128.5, "key": "Am"} for p in paths]}
        order = [{"folder": [], "items": [["p", "Warm Up"]]}]
        return export({"drive": self.drive, "playlists": [playlist], "order": order, **request},
                      backup_dir=os.path.join(self.work.name, "backups"), tags_io=FakeTags(), unlock=False,
                      running=lambda: False, analysis_of=lambda paths: {},
                      ids_of=lambda: {LIBRARY_ID: 3202501959, TAGS_ID: 281239013})

    def test_the_library_holds_the_standard_rows_and_nothing_else(self):
        library = blank.setup(self.drive, "msdos", 7, unlock=False, today=DAY)
        self.assertEqual(os.path.relpath(library, self.drive), "PIONEER/rekordbox/exportLibrary.db")
        db = sqlite3.connect(library)
        self.addCleanup(db.close)
        counts = {table: db.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0] for table in blank.TABLES}
        filled = {"menuItem": 27, "category": 22, "sort": 17, "color": 8, "property": 1}
        self.assertEqual(counts, {table: filled.get(table, 0) for table in blank.TABLES})
        self.assertEqual(db.execute("SELECT * FROM property").fetchone(),
                         ("DECKS", "1000", 0, "2026-05-02", 0, 7, "rekordbox", "70300"))
        self.assertEqual(db.execute("SELECT * FROM category WHERE category_id IN (1, 26)").fetchall(),
                         [(1, 1, 0, 0), (26, 27, 8, 1)])
        self.assertEqual(db.execute("SELECT * FROM sort WHERE sort_id IN (0, 6)").fetchall(),
                         [(0, 25, 1, 1, 0), (6, 1, 0, 0, 0)])
        self.assertEqual(db.execute("SELECT name FROM menuItem WHERE menuItem_id = 1").fetchone(), ("\ufffaGENRE\ufffb",))
        self.assertEqual(db.execute("PRAGMA journal_mode").fetchone(), ("wal",))
        self.assertEqual(read_export(self.drive, unlock=False), ({}, []))

    def test_a_mac_formatted_drive_keeps_the_export_hidden(self):
        library = blank.setup(self.drive, "hfs", unlock=False, today=DAY)
        self.assertEqual(sorted(os.listdir(os.path.dirname(library))), ["export.pdb", "exportExt.pdb", "exportLibrary.db"])
        self.assertEqual(os.path.relpath(library, self.drive), ".PIONEER/rekordbox/exportLibrary.db")

    def test_a_drive_that_cannot_be_written_is_left_as_it_was(self):
        with open(os.path.join(self.drive, "PIONEER"), "w"):
            pass
        with self.assertRaises(blank.Unprepared):
            blank.setup(self.drive, "msdos", unlock=False)
        self.assertEqual(os.listdir(self.drive), ["PIONEER"])

    def test_an_export_sets_a_blank_drive_up_and_fills_all_three_files(self):
        result = self.run_export([self.audio("one.wav"), self.audio("two.wav")], rekordbox=True, format="msdos")
        self.assertEqual((result.get("error"), result["playlists"], result["tracks"]), (None, 1, 2))
        folder = os.path.join(self.drive, "PIONEER", "rekordbox")
        with open(os.path.join(folder, "export.pdb"), "rb") as f:
            tracks, nodes = parse(f.read())
        held, listed = read_export(self.drive, unlock=False)
        self.assertEqual((tracks, nodes), (held, listed))
        self.assertEqual([(n["name"], n["order"], len(n["tracks"])) for n in nodes], [("Warm Up", 0, 2)])
        with open(os.path.join(folder, "exportLibrary.db"), "rb") as f, open(os.path.join(folder, SYNC_CORE), "rb") as g:
            self.assertEqual(f.read(), g.read())
        db = OneLibrary(os.path.join(folder, "exportLibrary.db"), unlock=False)
        self.addCleanup(db.close)
        self.assertEqual({(c.masterDbId, c.contentLink) for c in db.query(models.Content)}, {(3202501959, 0xD0700)})
        prop = db.get_property().one()
        self.assertEqual((prop.numberOfContents, prop.myTagMasterDBID), (2, 281239013))
        with open(os.path.join(folder, "exportExt.pdb"), "rb") as f:
            ext = f.read()
        row, = rows(ext, blank.EXT_TAG_OWNERS)
        self.assertEqual(struct.unpack_from("<I", ext, row + 24)[0], 281239013)


if __name__ == "__main__":
    unittest.main()
