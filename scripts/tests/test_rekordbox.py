"""Pure-function tests for modulr.rekordbox.reader.summarise (no rekordbox needed).
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox
"""
import os
import sys
import unittest
from types import SimpleNamespace as NS

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.pipelines import AnalysePipeline
import json
import tempfile

from modulr.rekordbox.reader import (analysed, grid_runs, pad_colours, playlist_rows, preferred, read,
                                     summarise)


def content(cid, path, deleted=0):
    return NS(ID=cid, FolderPath=path, rb_local_deleted=deleted)


class SummariseTests(unittest.TestCase):
    def test_counts_cues_and_playlists_per_track(self):
        contents = [content(1, "/m/a.mp3"), content(2, "/m/b.mp3")]
        cues = [NS(ContentID=1), NS(ContentID=1), NS(ContentID="2")]
        songs = [NS(ContentID="1")]
        self.assertEqual([{k: t[k] for k in ("path", "cues", "playlists")} for t in summarise(contents, cues, songs)], [
            {"path": "/m/a.mp3", "cues": 2, "playlists": 1},
            {"path": "/m/b.mp3", "cues": 1, "playlists": 0},
        ])

    def test_marks_in_time_order_with_loops(self):
        cues = [NS(ContentID=1, InMsec=9000, Kind=0, OutMsec=-1, ColorTableIndex=None),
                NS(ContentID=1, InMsec=500, Kind=5, OutMsec=4500, ColorTableIndex=43),
                NS(ContentID=1, InMsec=None, Kind=1, OutMsec=-1, ColorTableIndex=0),
                NS(ContentID=1, InMsec=7000, Kind=2, OutMsec=-1, ColorTableIndex=99)]
        track = summarise([content(1, "/m/a.mp3")], cues, [])[0]
        self.assertEqual(track["marks"], [{"ms": 500, "kind": 5, "end": 4500, "colour": 43},
                                          {"ms": 7000, "kind": 2}, {"ms": 9000, "kind": 0}])

    def test_skips_streaming_and_missing_paths(self):
        contents = [content(1, "spotify:track:abc"), content(2, None), content(3, "/m/c.mp3")]
        self.assertEqual([t["path"] for t in summarise(contents, [], [])], ["/m/c.mp3"])

    def test_skips_locally_deleted(self):
        self.assertEqual(summarise([content(1, "/m/a.mp3", deleted=1)], [], []), [])


class GridTests(unittest.TestCase):
    def test_steady_grid_is_one_run(self):
        times = [0.025, 0.494, 0.963, 1.431]
        self.assertEqual(grid_runs(times, [128.0] * 4, [1, 2, 3, 4]), [[0.025, 128.0, 4, 1]])

    def test_tempo_change_or_jump_starts_a_new_run(self):
        times = [0.0, 0.5, 1.0, 1.4, 1.8, 5.0]
        runs = grid_runs(times, [120.0, 120.0, 120.0, 150.0, 150.0, 150.0], [3, 4, 1, 2, 3, 4])
        self.assertEqual(runs, [[0.0, 120.0, 3, 3], [1.4, 150.0, 2, 2], [5.0, 150.0, 1, 4]])

    def test_beats_without_a_tempo_are_dropped(self):
        self.assertEqual(grid_runs([0.0, 0.5], [0.0, 120.0], [1, 2]), [[0.5, 120.0, 1, 2]])

    def test_grid_joins_its_track(self):
        tracks = summarise([content(1, "/m/a.mp3"), content(2, "/m/b.mp3")], [], [], {"1": [[0.0, 120.0, 8, 1]]})
        self.assertEqual(tracks[0]["grid"], [[0.0, 120.0, 8, 1]])
        self.assertNotIn("grid", tracks[1])


def song(number, path):
    return NS(TrackNo=number, Content=NS(FolderPath=path) if path is not None else None)


class PlaylistRowTests(unittest.TestCase):
    def test_ordinary_playlists_in_track_order_with_their_folder(self):
        playlists = [
            NS(ID=1, Name="Sets", Attribute=1, ParentID="root", Songs=[]),
            NS(ID=2, Name="Warm Up", Attribute=0, ParentID="1",
               Songs=[song(2, "/m/b.mp3"), song(1, "/m/a.mp3")]),
            NS(ID=3, Name="Top Rated", Attribute=4, ParentID="root", Songs=[]),
        ]
        self.assertEqual(playlist_rows(playlists),
                         [{"id": "2", "name": "Warm Up", "folder": "Sets", "paths": ["/m/a.mp3", "/m/b.mp3"]}])

    def test_keeps_only_real_files_and_skips_deleted_playlists(self):
        playlists = [
            NS(ID=1, Name="Mix", Attribute=0, ParentID="root",
               Songs=[song(1, "spotify:track:abc"), song(2, None), song(3, "/m/c.mp3")]),
            NS(ID=2, Name="Gone", Attribute=0, ParentID="root", Songs=[], rb_local_deleted=1),
        ]
        self.assertEqual(playlist_rows(playlists), [{"id": "1", "name": "Mix", "folder": "", "paths": ["/m/c.mp3"]}])


class PadColourTests(unittest.TestCase):
    def test_selected_scheme_is_read(self):
        settings = {"hotCueColor": {"selectPallet": "COLORFULL", "pallets": [
            {"name": "OTHER", "A": {"red": "1", "green": "2", "blue": "3"}},
            {"name": "COLORFULL", "A": {"red": "255", "green": "0", "blue": "23"}, "B": {"red": "0", "green": "196", "blue": "255"}}]}}
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
            json.dump(settings, f)
        try:
            self.assertEqual(pad_colours(f.name), {"A": [255, 0, 23], "B": [0, 196, 255]})
        finally:
            os.unlink(f.name)

    def test_missing_settings_give_nothing(self):
        self.assertEqual(pad_colours("/nonexistent/settings.json"), {})


class AnalysisTests(unittest.TestCase):
    def test_analysed_keeps_decimals_and_skips_unanalysed(self):
        rows = [NS(FolderPath="/m/A.mp3", BPM=12750, KeyID=1, rb_local_deleted=0),
                NS(FolderPath="/m/b.mp3", BPM=12800, KeyID=2, rb_local_deleted=0),
                NS(FolderPath="/m/c.mp3", BPM=0, KeyID=1, rb_local_deleted=0),
                NS(FolderPath="/m/d.mp3", BPM=12800, KeyID=None, rb_local_deleted=0)]
        self.assertEqual(analysed(rows, {"1": "Fm", "2": "Am"}),
                         {"/m/a.mp3": ("/m/A.mp3", "Fm", 127.5), "/m/b.mp3": ("/m/b.mp3", "Am", 128)})

    def test_source_setting(self):
        self.assertTrue(preferred({"MODULR_ANALYSIS_SOURCE": "rekordbox"}))
        self.assertFalse(preferred({}))

    def test_pipeline_uses_rekordbox_only_when_chosen(self):
        pipeline = AnalysePipeline(analyser=object(), rekordbox={"/m/a.mp3": ("/m/a.mp3", "Fm", 127.5)})
        os.environ["MODULR_ANALYSIS_SOURCE"] = "rekordbox"
        try:
            self.assertEqual(pipeline._from_rekordbox("/m/A.mp3"), ("Fm", 127.5))
            self.assertIsNone(pipeline._from_rekordbox("/m/other.mp3"))
        finally:
            del os.environ["MODULR_ANALYSIS_SOURCE"]
        self.assertIsNone(pipeline._from_rekordbox("/m/a.mp3"))


class ReadTests(unittest.TestCase):
    def test_missing_library_reports_error(self):
        out = read("/nonexistent/master.db")
        self.assertEqual(out["tracks"], [])
        self.assertIn("not found", out["error"])


if __name__ == "__main__":
    unittest.main()
