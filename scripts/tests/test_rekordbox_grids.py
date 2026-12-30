"""Tests for modulr.rekordbox.grids, against analysis files built in a temporary folder.
Run from project root:  python3 -m unittest scripts.tests.test_rekordbox_grids
"""
import os
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.rekordbox.backup import ANALYSIS_PREFIX
from modulr.rekordbox.export import compose, path_tag
from modulr.rekordbox.grids import (
    GRID2_TAG,
    files,
    grid_tag,
    moved_by,
    plan,
    retimed,
    tag,
    valid,
    with_tag,
    write,
)
from modulr.rekordbox.usb import grid, tags

GRID = [[0.25, 120.0, 8, 3]]
WAVE = tag(b"PWAV", b"\0\0\0\x02\0\x01\0\0", b"\x01\x02")


def extended(first_ms, last_ms):
    anchors = struct.pack(">HHI", 1, 12000, first_ms) + struct.pack(">HHI", 4, 12000, last_ms)
    return tag(GRID2_TAG, b"\0" * 4 + struct.pack(">I", 0x01000002) + b"\0" * 4 + anchors + b"\0" * 16)


class Content:
    def __init__(self, analysis="/PIONEER/USBANLZ/P001/0000ABCD/ANLZ0000.DAT", bpm=12000):
        self.AnalysisDataPath, self.BPM = analysis, bpm


class GridFileTests(unittest.TestCase):
    def test_valid_takes_whole_grids_only(self):
        self.assertEqual(valid([[0, 120, 8, 1]]), [[0.0, 120.0, 8, 1]])
        for bad in ([[-0.1, 120, 8, 1]], [[0, 0, 8, 1]], [[0, 120, 0, 1]], [[0, 120, 8, 5]], [[0, 120, 8]],
                    [[0, 120, 8, 1], ["x", 120, 8, 1]], None):
            self.assertEqual(valid(bad), [])

    def test_grid_is_replaced_and_the_rest_kept(self):
        data = compose([path_tag("/a.mp3"), grid_tag(GRID), WAVE])
        new = [[0.1, 60.0, 4, 1]]
        out = with_tag(data, b"PQTZ", grid_tag(new))
        self.assertEqual([kind for kind, *_ in tags(out)], [b"PPTH", b"PQTZ", b"PWAV"])
        self.assertEqual(grid(out), new)
        self.assertEqual(struct.unpack_from(">I", out, 8)[0], len(out))
        self.assertEqual(out[-len(WAVE):], WAVE)

    def test_grid_is_added_to_a_file_without_one(self):
        out = with_tag(compose([path_tag("/a.mp3"), WAVE]), b"PQTZ", grid_tag(GRID))
        self.assertEqual(grid(out), GRID)
        self.assertEqual(struct.unpack_from(">I", out, 8)[0], len(out))

    def test_unreadable_file_is_left(self):
        self.assertIsNone(with_tag(b"not an analysis file", b"PQTZ", grid_tag(GRID)))

    def test_moved_by_wants_only_a_move(self):
        self.assertEqual(moved_by(GRID, [[0.255, 120.0, 8, 3]]), 5)
        self.assertIsNone(moved_by(GRID, [[0.255, 121.0, 8, 3]]))
        self.assertIsNone(moved_by(GRID, [[0.255, 120.0, 7, 3]]))
        self.assertIsNone(moved_by(GRID, GRID + GRID))

    def test_parses_with_pyrekordbox(self):
        try:
            from pyrekordbox.anlz import AnlzFile
        except ImportError:
            self.skipTest("pyrekordbox is not installed")
        data = with_tag(compose([path_tag("/a.mp3"), grid_tag(GRID), WAVE]), b"PQTZ", grid_tag([[0.1, 60.0, 4, 1]]))
        parsed = AnlzFile.parse(data).get_tag("PQTZ")
        self.assertEqual([round(t, 3) for t in parsed.get_times()], [0.1, 1.1, 2.1, 3.1])
        self.assertEqual(list(parsed.get_beats()), [1, 2, 3, 4])


class GridWriteTests(unittest.TestCase):
    def library(self, work, ext=None):
        share = os.path.join(work, "share")
        folder = os.path.join(share, "PIONEER/USBANLZ/P001/0000ABCD")
        os.makedirs(folder)
        dat = os.path.join(folder, "ANLZ0000.DAT")
        with open(dat, "wb") as f:
            f.write(compose([path_tag("/a.mp3"), grid_tag(GRID), WAVE]))
        if ext is not None:
            with open(dat[:-3] + "EXT", "wb") as f:
                f.write(compose([path_tag("/a.mp3"), ext]))
        return share, dat

    def test_plan_waits_for_files_rekordbox_has_not_analysed(self):
        with tempfile.TemporaryDirectory() as work:
            share, dat = self.library(work)
            known = {"/a.mp3": Content(), "/b.mp3": Content(analysis="")}
            edits = [{"path": "/a.mp3", "grid": GRID}, {"path": "/b.mp3", "grid": GRID},
                     {"path": "/c.mp3", "grid": GRID}, {"path": "/a.mp3", "grid": []}]
            jobs, waiting = plan(edits, known, str, share)
        self.assertEqual([(path, runs, file) for path, _, runs, file in jobs], [("/a.mp3", GRID, dat)])
        self.assertEqual(waiting, ["/b.mp3", "/c.mp3"])

    def test_retimed_only_for_a_changed_single_tempo(self):
        same, changed = Content(bpm=12000), Content(bpm=12000)
        jobs = [("/a", same, GRID, ""), ("/b", changed, [[0.25, 60.0, 4, 3]], ""),
                ("/c", Content(), [[0.0, 60.0, 4, 1], [9.0, 90.0, 4, 1]], "")]
        self.assertEqual(retimed(jobs), [(changed, 6000)])

    def test_write_backs_up_then_replaces(self):
        with tempfile.TemporaryDirectory() as work:
            share, dat = self.library(work)
            with open(dat, "rb") as f:
                before = f.read()
            new = [[0.3, 121.5, 6, 1]]
            backups = os.path.join(work, "backups")
            os.makedirs(backups)
            written, notes = write([("/a.mp3", Content(), new, dat)], share, backups)
            self.assertEqual((written, notes), (["/a.mp3"], []))
            with open(dat, "rb") as f:
                self.assertEqual(grid(f.read()), new)
            folder, = [n for n in os.listdir(backups) if n.startswith(ANALYSIS_PREFIX)]
            with open(os.path.join(backups, folder, os.path.relpath(dat, share)), "rb") as f:
                self.assertEqual(f.read(), before)
            self.assertFalse(os.path.exists(dat + ".modulr"))

    def test_extended_grid_follows_a_move_only(self):
        with tempfile.TemporaryDirectory() as work:
            _, dat = self.library(work, extended(250, 3750))
            ext = dat[:-3] + "EXT"
            changed, note = files(dat, [[0.26, 120.0, 8, 3]])
            self.assertIsNone(note)
            start = next(s for kind, s, _, _ in tags(changed[ext]) if kind == GRID2_TAG)
            self.assertEqual(struct.unpack_from(">I", changed[ext], start + 28)[0], 260)
            self.assertEqual(struct.unpack_from(">I", changed[ext], start + 36)[0], 3760)
            changed, note = files(dat, [[0.25, 60.0, 4, 3]])
            self.assertEqual(list(changed), [dat])
            self.assertEqual(note, "extended grid left as rekordbox made it")

    def test_unreadable_analysis_is_a_note(self):
        with tempfile.TemporaryDirectory() as work:
            dat = os.path.join(work, "ANLZ0000.DAT")
            with open(dat, "wb") as f:
                f.write(b"junk")
            written, notes = write([("/a.mp3", Content(), GRID, dat)], work, os.path.join(work, "backups"))
        self.assertEqual(written, [])
        self.assertEqual(notes, [{"path": "/a.mp3", "note": "analysis file could not be read"}])


if __name__ == "__main__":
    unittest.main()
