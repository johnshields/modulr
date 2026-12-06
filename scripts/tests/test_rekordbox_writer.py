"""Pure-function tests for modulr.rekordbox.writer (no rekordbox needed).
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox_writer
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox.writer import (backup, dedupe, fold, merge, merge_name, plan_relocations,
                                     relocate, remap, save_analysis, stale_backups, sync)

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


class FakeContent:
    def __init__(self, path):
        self.FolderPath = path
        self.OrgFolderPath = path
        self.FileNameL = os.path.basename(path)


class FakeDb:
    def __init__(self, fail=(), fail_save=()):
        self.fail, self.fail_save, self.saved = set(fail), set(fail_save), []

    def update_content_path(self, content, path, save, check_path, commit):
        if save:
            if path in self.fail_save:
                raise OSError("bad ANLZ")
            self.saved.append(path)
            return
        content.FolderPath = path
        if path in self.fail:
            raise OSError("bad ANLZ")
        content.OrgFolderPath = path
        content.FileNameL = os.path.basename(path)


class RelocationTests(unittest.TestCase):
    def known(self, *paths):
        return {fold(p): FakeContent(p) for p in paths}

    def test_plans_known_files_only(self):
        known = self.known(A)
        moves, skipped = plan_relocations(
            [{"from": A, "to": B}, {"from": C, "to": D}], known, exists=lambda p: True)
        self.assertEqual([(m[1], m[2]) for m in moves], [(A, B)])
        self.assertEqual(skipped, [])

    def test_skips_format_change_taken_path_and_missing_file(self):
        known = self.known(A, B, C)
        moves, skipped = plan_relocations([
            {"from": A, "to": "/m/a.wav"},
            {"from": B, "to": C},
            {"from": C, "to": D},
        ], known, exists=lambda p: p != D)
        self.assertEqual(moves, [])
        self.assertEqual([s["reason"] for s in skipped],
                         ["format changed", "already in rekordbox as another track", "file missing"])

    def test_case_only_rename_is_ignored(self):
        moves, skipped = plan_relocations([{"from": A, "to": "/M/A.mp3"}], self.known(A),
                                          exists=lambda p: True)
        self.assertEqual((moves, skipped), ([], []))

    def test_relocate_updates_known_and_rolls_back_failures(self):
        known = self.known(A, C)
        a, c = known[fold(A)], known[fold(C)]
        relocated, skipped = relocate(FakeDb(fail={D}), [(a, A, B), (c, C, D)], known)
        self.assertEqual(relocated, [{"from": A, "to": B}])
        self.assertEqual(a.FolderPath, B)
        self.assertIs(known[fold(B)], a)
        self.assertNotIn(fold(A), known)
        self.assertEqual((c.FolderPath, c.FileNameL), (C, "c.mp3"))
        self.assertEqual(skipped[0]["from"], C)

    def test_analysis_saved_only_for_relocated_and_failures_are_notes(self):
        a, c, e = FakeContent(A), FakeContent(C), FakeContent("/m/e.mp3")
        db = FakeDb(fail_save={D})
        notes = save_analysis(db, [(a, A, B), (c, C, D), (e, "/m/e.mp3", "/m/f.mp3")],
                              [{"from": A, "to": B}, {"from": C, "to": D}])
        self.assertEqual(db.saved, [B])
        self.assertEqual([n["from"] for n in notes], [C])

    def test_remap_base(self):
        self.assertEqual(remap([A, C], [{"from": A, "to": B}]), [B, C])
        self.assertIsNone(remap(None, [{"from": A, "to": B}]))

    def test_renamed_track_merges_as_one(self):
        # Base and rekordbox read the new path after relocation; nothing is added twice.
        base = remap([A, C], [{"from": A, "to": B}])
        self.assertEqual(merge(base, [B, C], [B, C]), [B, C])


class SyncTests(unittest.TestCase):
    def test_nothing_written_while_rekordbox_runs(self):
        with tempfile.NamedTemporaryFile(suffix=".db") as db:
            out = sync({"playlists": []}, db_path=db.name, running=lambda: True)
        self.assertEqual(out, {"error": "rekordbox is open"})

    def test_missing_library_reports_error(self):
        out = sync({"playlists": []}, db_path="/nonexistent/master.db")
        self.assertIn("not found", out["error"])


if __name__ == "__main__":
    unittest.main()
