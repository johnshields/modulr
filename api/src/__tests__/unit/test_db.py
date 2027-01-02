"""test_db

Checks the library schema and its migrations.
"""

import sqlite3
import unittest
from pathlib import Path

DATABASE = Path(__file__).resolve().parents[2] / "db"
OLD_LIBRARY = Path(__file__).parents[1] / "fixtures" / "library_1_0_28.sql"
STEPS = [
    "migrations/001_favorites.sql",
    "migrations/001_cues_color.sql",
    "migrations/001_grids_set_aside.sql",
    "schemas/grids.sql",
    "migrations/001_grids_copy.sql",
]


def create(db):
    for path in sorted(DATABASE.glob("schemas/*.sql")):
        db.executescript(path.read_text())


def shape(db):
    objects = db.execute(
        "SELECT type, name, tbl_name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name"
    ).fetchall()
    tables = [name for kind, name, _ in objects if kind == "table"]
    columns = {
        table: db.execute(f'SELECT name, type, "notnull", pk FROM pragma_table_info(\'{table}\')').fetchall()
        for table in tables
    }
    return objects, columns


class LibrarySchemaTest(unittest.TestCase):
    def setUp(self):
        self.fresh = sqlite3.connect(":memory:")
        create(self.fresh)
        self.old = sqlite3.connect(":memory:")
        self.old.executescript(OLD_LIBRARY.read_text())
        create(self.old)
        for step in STEPS:
            self.old.executescript((DATABASE / step).read_text())

    def test_every_table_has_one_schema_file(self):
        tables = [name for kind, name, _ in shape(self.fresh)[0] if kind == "table"]
        self.assertEqual(tables, sorted(path.stem for path in DATABASE.glob("schemas/*.sql")))

    def test_an_old_library_reaches_the_current_schema(self):
        self.assertEqual(shape(self.old), shape(self.fresh))

    def test_column_upgrades_are_already_in_the_schema(self):
        for path in DATABASE.glob("upgrades/*.sql"):
            with self.assertRaises(sqlite3.OperationalError, msg=path.name):
                self.fresh.executescript(path.read_text())

    def test_favorites_keep_their_rows(self):
        rows = self.old.execute("SELECT uid, kind, path, deleted_at FROM favorites ORDER BY uid").fetchall()
        self.assertEqual(rows, [
            ("FAV_1", "track", "/music/a.mp3", None),
            ("FAV_2", "playlist", "PLS_1", None),
            ("FAV_3", "folder", "/music", "2026-12-01T00:00:00.000Z"),
        ])

    def test_cues_keep_their_color(self):
        self.assertEqual(self.old.execute("SELECT uid, color FROM cues ORDER BY uid").fetchall(),
                         [("CUE_1", 42), ("CUE_2", None)])

    def test_grids_keep_their_rows_and_gain_a_uid(self):
        rows = self.old.execute("SELECT uid, path_key, runs, original, moved FROM grids ORDER BY id").fetchall()
        self.assertEqual([row[1:] for row in rows],
                         [("/music/a.mp3", "[1]", "[2]", "[1,5]"), ("/music/b.mp3", "[3]", "[4]", "[1,0]")])
        uids = [row[0] for row in rows]
        self.assertEqual(len(set(uids)), 2)
        for uid in uids:
            self.assertRegex(uid, r"^GRD_[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$")


if __name__ == "__main__":
    unittest.main()
