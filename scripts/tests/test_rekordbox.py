"""Pure-function tests for modulr.rekordbox.reader.summarise (no rekordbox needed).
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox
"""
import os
import sys
import unittest
from types import SimpleNamespace as NS

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox.reader import read, summarise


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


class ReadTests(unittest.TestCase):
    def test_missing_library_reports_error(self):
        out = read("/nonexistent/master.db")
        self.assertEqual(out["tracks"], [])
        self.assertIn("not found", out["error"])


if __name__ == "__main__":
    unittest.main()
