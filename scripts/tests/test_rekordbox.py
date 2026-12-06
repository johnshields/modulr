"""Pure-function tests for modulr.rekordbox.reader.summarise (no rekordbox needed).
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox
"""
import os
import sys
import unittest
from types import SimpleNamespace as NS

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.pipelines import AnalysePipeline
from modulr.rekordbox.reader import analysed, preferred, read, summarise


def content(cid, path, deleted=0):
    return NS(ID=cid, FolderPath=path, rb_local_deleted=deleted)


class SummariseTests(unittest.TestCase):
    def test_counts_cues_and_playlists_per_track(self):
        contents = [content(1, "/m/a.mp3"), content(2, "/m/b.mp3")]
        cues = [NS(ContentID=1), NS(ContentID=1), NS(ContentID="2")]
        songs = [NS(ContentID="1")]
        self.assertEqual(summarise(contents, cues, songs), [
            {"path": "/m/a.mp3", "cues": 2, "playlists": 1},
            {"path": "/m/b.mp3", "cues": 1, "playlists": 0},
        ])

    def test_skips_streaming_and_missing_paths(self):
        contents = [content(1, "spotify:track:abc"), content(2, None), content(3, "/m/c.mp3")]
        self.assertEqual([t["path"] for t in summarise(contents, [], [])], ["/m/c.mp3"])

    def test_skips_locally_deleted(self):
        self.assertEqual(summarise([content(1, "/m/a.mp3", deleted=1)], [], []), [])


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
