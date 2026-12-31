"""Pure-function tests for modulr.rekordbox.writer (no rekordbox needed).
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox_writer
"""
import os
import sys
import tempfile
import unittest
from types import SimpleNamespace as NS

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox.backup import backup, stale_backups
from modulr.rekordbox.reader import folder_names
from modulr.rekordbox.relocate import (analysis_has_cues, common_bit_depths, plan_relocations, relocate, remap,
                                       save_analysis, shift_cue, shift_grid)
from modulr.rekordbox.writer import (Details, arrange, changed_since, dedupe, drop_emptied, fold, folder_at,
                                     is_filename_title, merge, merge_name, merge_order, missing_folders, move_to,
                                     plan_order, sync)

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
        relocated, skipped = relocate(FakeDb(fail={D}), [(a, A, B, None), (c, C, D, None)], known)
        self.assertEqual(relocated, [{"from": A, "to": B}])
        self.assertEqual(a.FolderPath, B)
        self.assertIs(known[fold(B)], a)
        self.assertNotIn(fold(A), known)
        self.assertEqual((c.FolderPath, c.FileNameL), (C, "c.mp3"))
        self.assertEqual(skipped[0]["from"], C)

    def test_analysis_saved_only_for_relocated_and_failures_are_notes(self):
        a, c, e = FakeContent(A), FakeContent(C), FakeContent("/m/e.mp3")
        db = FakeDb(fail_save={D})
        notes = save_analysis(db, [(a, A, B, None), (c, C, D, None), (e, "/m/e.mp3", "/m/f.mp3", None)],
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


class FakeCue:
    def __init__(self, ms, out_ms=-1):
        self.InMsec, self.InFrame = ms, round(ms * 0.15)
        self.OutMsec, self.OutFrame = out_ms, round(out_ms * 0.15) if out_ms > 0 else 0


class FakeTag:
    def __init__(self, kind, times=(), entries=()):
        self.type, self._times = kind, list(times)
        self.content = type("C", (), {"entries": list(entries)})()

    def get_times(self):
        return list(self._times)

    def set_times(self, times):
        self._times = list(times)


class FakeAnlz:
    def __init__(self, *tags):
        self.tags = list(tags)


class ConversionTests(unittest.TestCase):
    def test_wav_to_mp3_needs_an_offset(self):
        known = {fold("/m/a.wav"): FakeContent("/m/a.wav")}
        rows = [{"from": "/m/a.wav", "to": "/m/a.mp3"}]
        moves, skipped = plan_relocations(rows, known, exists=lambda p: True)
        self.assertEqual((moves, skipped[0]["reason"]), ([], "format changed"))
        rows[0]["offset_ms"] = 25.06
        moves, skipped = plan_relocations(rows, known, exists=lambda p: True, type_of=lambda p: 1)
        self.assertEqual(([m[3] for m in moves], skipped), ([25.06], []))

    def test_shift_cue_keeps_frames_in_step(self):
        hot, loop = FakeCue(1000), FakeCue(2000, 4000)
        shift_cue(hot, 25.06)
        shift_cue(loop, 25.06)
        self.assertEqual((hot.InMsec, hot.InFrame, hot.OutMsec), (1025, 154, -1))
        self.assertEqual((loop.InMsec, loop.OutMsec, loop.OutFrame), (2025, 4025, 604))

    def test_shift_grid_moves_both_grids_only(self):
        files = {"a.DAT": FakeAnlz(FakeTag("PQTZ", [0.003, 0.438])),
                 "a.EXT": FakeAnlz(FakeTag("PQT2", [0.003, 393.047]), FakeTag("PCOB")),
                 "a.2EX": FakeAnlz(FakeTag("PWV7"))}
        self.assertEqual(shift_grid(files, 25), ["a.DAT", "a.EXT"])
        self.assertEqual([round(t, 3) for t in files["a.DAT"].tags[0].get_times()], [0.028, 0.463])

    def test_cue_copies_in_analysis_block_the_shift(self):
        self.assertFalse(analysis_has_cues({"a": FakeAnlz(FakeTag("PCOB"), FakeTag("PQTZ"))}))
        self.assertTrue(analysis_has_cues({"a": FakeAnlz(FakeTag("PCO2", entries=[1]))}))

    def test_common_bit_depths(self):
        rows = [type("R", (), {"FileType": t, "BitDepth": d})() for t, d in ((1, 16), (1, 16), (1, 24), (11, 24))]
        self.assertEqual(common_bit_depths(rows), {1: 16, 11: 24})


class FakeTags:
    def __init__(self, title=None, artist=None, genres=None):
        self.title, self.artist, self.genres = title, artist, dict(genres or {})

    def read_frame(self, path, frame):
        return self.genres.get(path) if frame == "genre" else None

    def read_title(self, path):
        return self.title

    def read_artist(self, path):
        return self.artist


class DetailsTests(unittest.TestCase):
    def entry(self, title, artist_id=None, path="/m/bunny_Abm_117.mp3"):
        return type("E", (), {"Title": title, "ArtistID": artist_id, "FolderPath": path})()

    def test_filename_titles(self):
        self.assertTrue(is_filename_title(""))
        self.assertTrue(is_filename_title("bunny_Abm_117", "/m/bunny_Abm_117.mp3"))
        self.assertTrue(is_filename_title("old-name_Abm_123"))
        self.assertFalse(is_filename_title("Bunny"))

    def test_missing_artist_and_stale_title_are_found(self):
        details = Details(db=None, tags=FakeTags("bunny_Abm_117", "Tourist"))
        self.assertEqual(details.changes(self.entry("bunny_Abm_117"), "/m/bunny_Abm_117.mp3"), {"artist": "Tourist"})
        stale = self.entry("the-basement-is-burning-2_Abm_123", artist_id=1)
        self.assertEqual(Details(None, FakeTags("the-basement_B_123", "X")).changes(stale, stale.FolderPath),
                         {"title": "the-basement_B_123"})

    def test_hand_set_values_are_kept(self):
        details = Details(db=None, tags=FakeTags("bunny_Abm_117", "Tourist"))
        self.assertEqual(details.changes(self.entry("Bunny (my edit)", artist_id=5), "/m/bunny_Abm_117.mp3"), {})

    def test_edition_tailed_artist_is_repaired_only_when_the_file_agrees(self):
        tailed = type("E", (), {"Title": "escalate", "ArtistID": 7, "FolderPath": "/m/escalate.mp3",
                                "Artist": type("A", (), {"Name": "Jonah, Ben Böhmer, HAAi Extended"})()})()
        self.assertTrue(Details.needed(tailed))
        fixed = Details(None, FakeTags("escalate", "Jonah, Ben Böhmer, HAAi")).changes(tailed, tailed.FolderPath)
        self.assertEqual(fixed, {"artist": "Jonah, Ben Böhmer, HAAi"})
        other = Details(None, FakeTags("escalate", "Someone Else")).changes(tailed, tailed.FolderPath)
        self.assertEqual(other, {})
        decomposed = Details(None, FakeTags("escalate", "Jonah, Ben Bo\u0308hmer, HAAi"))
        umlaut = type("E", (), {"Title": "escalate", "ArtistID": 9, "FolderPath": "/m/escalate.mp3",
                                "Artist": type("A", (), {"Name": "Jonah, Ben B\u00f6hmer, HAAi Extended"})()})()
        self.assertEqual(decomposed.changes(umlaut, umlaut.FolderPath), {"artist": "Jonah, Ben B\u00f6hmer, HAAi"})
        radio = type("E", (), {"Title": "plasma", "ArtistID": 8, "FolderPath": "/m/plasma.mp3",
                               "Artist": type("A", (), {"Name": "Radiotrance"})()})()
        self.assertFalse(Details.needed(radio))

    def test_a_tag_edit_overwrites_only_what_differs(self):
        entry = NS(Title="Old", ArtistID="7", Artist=NS(Name="Burial"), AlbumID=None, GenreID="3",
                   Genre=NS(Name="Garage"), ReleaseYear=2007)
        found = Details(None, FakeTags()).edited(entry, {"title": "New", "artist": "Burial", "album": "Untrue",
                                                         "genre": "garage", "year": "2007-11-05"})
        self.assertEqual(found, {"title": "New", "album": "Untrue", "genre": "garage"})
        self.assertEqual(Details.year("1999"), 1999)
        self.assertIsNone(Details.year("99"))

    def test_cheap_prefilter(self):
        self.assertTrue(Details.needed(self.entry("bunny_Abm_117")))
        self.assertFalse(Details.needed(self.entry("bunny_Abm_117", artist_id=1)))
        self.assertTrue(Details.needed(self.entry("old_Abm_123", artist_id=1)))


class GenreTests(unittest.TestCase):
    def entry(self, path, genre=None):
        g = type("G", (), {"Name": genre})() if genre else None
        return type("E", (), {"Title": "t", "ArtistID": 1, "FolderPath": path, "GenreID": 3 if genre else None,
                              "Genre": g})()

    def test_plan_fills_only_the_empty_side(self):
        tags = FakeTags(genres={"/m/a.mp3": "House", "/m/c.mp3": "Techno", "/m/d.mp3": "Dance"})
        rows = [self.entry("/m/a.mp3"), self.entry("/m/b.mp3", "Electro"),
                self.entry("/m/c.mp3", "Trance"), self.entry("/m/d.mp3", "Dance"), self.entry("/m/e.mp3")]
        into, out = Details(None, tags).genre_plan(rows, exists=lambda p: True)
        self.assertEqual([(c.FolderPath, n) for c, n in into], [("/m/a.mp3", "House")])
        self.assertEqual(out, [("/m/b.mp3", "Electro")])

    def test_missing_files_are_left_alone(self):
        into, out = Details(None, FakeTags(genres={"/m/a.mp3": "House"})).genre_plan(
            [self.entry("/m/a.mp3"), self.entry("/m/b.mp3", "Electro")], exists=lambda p: False)
        self.assertEqual((into, out), ([], []))

    def test_new_entries_take_the_file_genre(self):
        details = Details(None, FakeTags(title="t", artist="A", genres={"/m/a.mp3": "House"}))
        fresh = type("E", (), {"Title": "a", "ArtistID": None, "FolderPath": "/m/a.mp3", "GenreID": None, "Genre": None})()
        self.assertEqual(details.changes(fresh, "/m/a.mp3").get("genre"), "House")


class SyncTests(unittest.TestCase):
    def test_nothing_written_while_rekordbox_runs(self):
        with tempfile.NamedTemporaryFile(suffix=".db") as db:
            out = sync({"playlists": []}, db_path=db.name, running=lambda: True)
        self.assertEqual(out, {"error": "rekordbox is open"})

    def test_missing_library_reports_error(self):
        out = sync({"playlists": []}, db_path="/nonexistent/master.db")
        self.assertIn("not found", out["error"])


class FakeRows(list):
    def count(self):
        return len(self)


class FolderDb:
    def __init__(self, *rows):
        self.rows = list(rows)

    def get_playlist(self, ID=None, ParentID=None):
        if ID is not None:
            return next((r for r in self.rows if str(r.ID) == str(ID)), None)
        return FakeRows(r for r in self.rows if ParentID is None or r.ParentID == ParentID)

    def create_playlist_folder(self, name, parent=None):
        row = NS(ID=str(len(self.rows) + 100), Name=name, Attribute=1,
                 ParentID=parent.ID if parent else "root", Seq=1)
        self.rows.append(row)
        return row

    def move_playlist(self, playlist, parent=None, seq=None):
        if parent is not None:
            playlist.ParentID = parent.ID
            return
        level = sorted((r for r in self.rows if r.ParentID == playlist.ParentID and r is not playlist),
                       key=lambda r: r.Seq)
        level.insert(seq - 1, playlist)
        for place, moved in enumerate(level, start=1):
            moved.Seq = place

    def delete_playlist(self, playlist):
        self.rows.remove(playlist)


def row(ident, name, parent="root", folder=False, seq=1):
    return NS(ID=ident, Name=name, Attribute=1 if folder else 0, ParentID=parent, Seq=seq)


class FolderTests(unittest.TestCase):
    def test_folder_names_run_from_the_outermost(self):
        rows = [row("1", "Sets", folder=True), row("2", "2026", "1", folder=True), row("3", "Warm Up", "2")]
        by_id = {r.ID: r for r in rows}
        self.assertEqual(folder_names(rows[2], by_id), ["Sets", "2026"])
        self.assertEqual(folder_names(rows[0], by_id), [])

    def test_folder_merges_like_a_name(self):
        self.assertEqual(merge_name(None, ["Mine"], []), ["Mine"])
        self.assertEqual(merge_name(None, ["Mine"], ["Theirs"]), ["Theirs"])
        self.assertEqual(merge_name(["Sets"], [], ["Sets"]), [])
        self.assertEqual(merge_name(["Sets"], ["Sets"], ["Sets", "2026"]), ["Sets", "2026"])

    def test_folder_at_reuses_and_makes_folders(self):
        db = FolderDb(row("1", "Sets", folder=True), row("9", "sets"))
        found = folder_at(db, ["sets", "2026"])
        self.assertEqual((found.Name, found.ParentID), ("2026", "1"))
        self.assertIsNone(folder_at(db, []))
        self.assertEqual(len(db.rows), 3)

    def test_move_to_top_level_closes_the_gap_left_behind(self):
        moved, stays = row("3", "Warm Up", "1", seq=1), row("4", "Peak", "1", seq=2)
        db = FolderDb(row("1", "Sets", folder=True), row("2", "Mix", seq=2), moved, stays)
        move_to(db, moved, None)
        self.assertEqual((moved.ParentID, moved.Seq, stays.Seq), ("root", 3, 1))

    def test_only_emptied_folders_are_dropped(self):
        db = FolderDb(row("1", "Sets", folder=True), row("2", "2026", "1", folder=True),
                      row("5", "Kept", folder=True), row("6", "Mix", "5"))
        drop_emptied(db, ["2", "5", "6"])
        self.assertEqual([r.ID for r in db.rows], ["5", "6"])

    def test_a_folder_modulr_still_has_is_kept_when_emptied(self):
        db = FolderDb(row("1", "Sets", folder=True))
        drop_emptied(db, ["1"], kept={"1"})
        self.assertEqual([r.ID for r in db.rows], ["1"])

    def test_missing_folders_are_the_paths_rekordbox_lacks(self):
        db = FolderDb(row("1", "Sets", folder=True))
        self.assertEqual(missing_folders(db, [["sets"], ["Sets", "2026"], []]), [["Sets", "2026"]])
        self.assertEqual(len(db.rows), 1)


WARM, PEAK, SETS = ["p", "w"], ["p", "k"], ["f", "Sets"]


class OrderTests(unittest.TestCase):
    def level(self):
        return FolderDb(row("1", "Sets", folder=True, seq=1), row("2", "Warm Up", seq=2),
                        row("3", "Only in rekordbox", seq=3), row("4", "Peak", seq=4))

    def names(self, db):
        return [r.Name for r in sorted(db.rows, key=lambda r: r.Seq)]

    def test_first_meeting_follows_a_hand_order_or_else_rekordbox(self):
        self.assertEqual(merge_order(None, [PEAK, WARM], [WARM, PEAK], hand=True), [PEAK, WARM])
        self.assertEqual(merge_order(None, [PEAK, WARM], [WARM, PEAK], hand=False), [WARM, PEAK])
        self.assertEqual(merge_order(None, [PEAK, WARM], [], hand=False), [PEAK, WARM])

    def test_the_side_that_changed_leads_and_modulr_wins_a_tie(self):
        base = [WARM, PEAK]
        self.assertEqual(merge_order(base, [WARM, PEAK], [PEAK, WARM], hand=True), [PEAK, WARM])
        self.assertEqual(merge_order(base, [PEAK, WARM], [WARM, PEAK], hand=True), [PEAK, WARM])
        self.assertEqual(merge_order(base, [PEAK, WARM, SETS], [SETS, WARM, PEAK], hand=True), [PEAK, WARM, SETS])

    def test_folders_compare_by_name_ignoring_case(self):
        self.assertEqual(merge_order([["f", "sets"], WARM], [SETS, WARM], [WARM, ["f", "SETS"]], hand=True),
                         [WARM, ["f", "SETS"]])

    def test_modulr_order_reaches_rekordbox_around_its_own_playlists(self):
        db = self.level()
        (rows, items, final, result), = plan_order(
            db, [{"folder": [], "items": [PEAK, WARM, SETS], "hand": True}], {"2": "w", "4": "k"})
        arrange(db, rows, items, final)
        self.assertEqual(self.names(db), ["Peak", "Warm Up", "Only in rekordbox", "Sets"])
        self.assertFalse(result["pulled"])

    def test_rekordbox_order_is_pulled_when_modulr_did_not_change(self):
        db = self.level()
        (rows, _, _, result), = plan_order(
            db, [{"folder": [], "items": [WARM, PEAK, SETS], "base": [WARM, PEAK, SETS], "hand": True}],
            {"2": "w", "4": "k"})
        self.assertIsNone(rows)
        self.assertEqual((result["items"], result["pulled"]), ([SETS, WARM, PEAK], True))

    def test_a_level_rekordbox_lacks_is_skipped(self):
        self.assertEqual(plan_order(self.level(), [{"folder": ["Nowhere"], "items": [WARM]}], {}), [])

    def test_an_edited_playlist_is_not_taken_as_deleted(self):
        self.assertFalse(changed_since("Mix", [A, B], "Mix", ["/M/A.MP3", B]))
        self.assertTrue(changed_since("Mix", [A, B], "Mix", [A, B, C]))
        self.assertTrue(changed_since("Mix", [A, B], "Mix 2", [A, B]))


if __name__ == "__main__":
    unittest.main()
