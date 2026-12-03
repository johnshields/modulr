"""Pure-function tests for modulr.rekordbox.writer (no rekordbox needed).
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox_writer
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox.writer import backup, dedupe, merge, merge_name, stale_backups, sync

A, B, C, D = "/m/a.mp3", "/m/b.mp3", "/m/c.mp3", "/m/d.mp3"


class MergeTests(unittest.TestCase):
    def test_no_base_takes_theirs(self):
        self.assertEqual(merge(None, [A, B], [C, B]), [C, B])

    def test_no_base_and_nothing_theirs_keeps_mine(self):
        self.assertEqual(merge(None, [A, B], []), [A, B])

    def test_only_mine_changed(self):
        self.assertEqual(merge([A, B], [B, A, C], [A, B]), [B, A, C])

    def test_only_theirs_changed(self):
        self.assertEqual(merge([A, B], [A, B], [B, C]), [B, C])

    def test_both_changed_keeps_both_edits(self):
        # Mine added C and reordered; theirs removed A and added D.
        self.assertEqual(merge([A, B], [B, A, C], [B, D]), [B, C, D])

    def test_compares_ignoring_case(self):
        self.assertEqual(merge([A], ["/M/A.MP3"], [A, B]), [A, B])

    def test_name_merge(self):
        self.assertEqual(merge_name(None, "mine", "theirs"), "theirs")
        self.assertEqual(merge_name(None, "mine", None), "mine")
        self.assertEqual(merge_name("old", "old", "theirs"), "theirs")
        self.assertEqual(merge_name("old", "mine", "old"), "mine")
        self.assertEqual(merge_name("old", "mine", "theirs"), "mine")

    def test_dedupe_keeps_first(self):
        self.assertEqual(dedupe([A, B, "/M/A.MP3"]), [A, B])


class BackupTests(unittest.TestCase):
    def names(self, *stamps):
        return [f"master-{s}.db" for s in stamps]

    def test_keeps_newest_and_first_of_each_day(self):
        names = self.names("20261201-090000", "20261201-100000", "20261201-110000",
                           "20261202-090000", "20261202-100000", "20261202-110000")
        stale = stale_backups(names + ["other.txt"], keep=2, days=7)
        self.assertEqual(stale, self.names("20261201-100000", "20261201-110000"))

    def test_old_days_drop_out(self):
        names = self.names("20261201-090000", "20261202-090000", "20261203-090000")
        self.assertEqual(stale_backups(names, keep=1, days=1), self.names("20261201-090000", "20261202-090000"))

    def test_ignores_sidecars(self):
        self.assertEqual(stale_backups(["master-20261201-000000.db-wal"], keep=0, days=0), [])

    def test_backup_copies_database(self):
        with tempfile.TemporaryDirectory() as work:
            db = os.path.join(work, "master.db")
            with open(db, "w") as f:
                f.write("x")
            target = backup(db, os.path.join(work, "backups"))
            with open(target) as f:
                self.assertEqual(f.read(), "x")


class SyncTests(unittest.TestCase):
    def test_missing_library_reports_error(self):
        out = sync({"playlists": []}, db_path="/nonexistent/master.db")
        self.assertIn("not found", out["error"])


if __name__ == "__main__":
    unittest.main()
