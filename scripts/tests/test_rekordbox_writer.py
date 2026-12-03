"""Pure-function tests for modulr.rekordbox.writer (no rekordbox needed).
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox_writer
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox.writer import backup, fold, plan, send, stale_backups


class PlanTests(unittest.TestCase):
    def test_links_known_adds_existing_reports_missing_in_order(self):
        known = {fold("/m/a.mp3"): "A"}
        steps, missing = plan(["/m/new.mp3", "/m/a.mp3", "/m/gone.mp3"], known,
                              exists=lambda p: p == "/m/new.mp3")
        self.assertEqual(steps, [("add", "/m/new.mp3"), ("link", "A")])
        self.assertEqual(missing, ["/m/gone.mp3"])

    def test_known_path_matches_ignoring_case(self):
        steps, _ = plan(["/M/A.MP3"], {fold("/m/a.mp3"): "A"}, exists=lambda p: False)
        self.assertEqual(steps, [("link", "A")])

    def test_repeated_path_kept_once(self):
        steps, _ = plan(["/m/a.mp3", "/m/a.mp3"], {fold("/m/a.mp3"): "A"})
        self.assertEqual(steps, [("link", "A")])


class BackupTests(unittest.TestCase):
    def test_stale_backups_keeps_newest(self):
        names = [f"master-2026120{i}-000000.db" for i in range(1, 8)] + ["other.txt"]
        self.assertEqual(stale_backups(names, keep=5),
                         ["master-20261201-000000.db", "master-20261202-000000.db"])

    def test_stale_backups_ignores_sidecars(self):
        self.assertEqual(stale_backups(["master-20261201-000000.db-wal"], keep=0), [])

    def test_backup_copies_database(self):
        with tempfile.TemporaryDirectory() as work:
            db = os.path.join(work, "master.db")
            with open(db, "w") as f:
                f.write("x")
            target = backup(db, os.path.join(work, "backups"))
            self.assertTrue(os.path.exists(target))
            with open(target) as f:
                self.assertEqual(f.read(), "x")


class SendTests(unittest.TestCase):
    def test_missing_library_reports_error(self):
        out = send({"name": "p", "paths": ["/m/a.mp3"]}, db_path="/nonexistent/master.db")
        self.assertIn("not found", out["error"])

    def test_empty_playlist_reports_error(self):
        self.assertIn("no tracks", send({"name": "p", "paths": []})["error"])


if __name__ == "__main__":
    unittest.main()
