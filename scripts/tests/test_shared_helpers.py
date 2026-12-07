"""Shared helpers: ffmpeg argv, trailing-word trimming, MP4 frame reads and
single-tag writes, without ffmpeg or a real audio file.
Run from project root:  python3 -m unittest scripts.tests.test_shared_helpers
"""
import contextlib
import io
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.mastering.ffmpeg import FfmpegRunner
from modulr.metadata.naming import EDITION_WORDS, REMIX_KINDS, drop_trailing
from modulr.metadata.tags import (
    _MP4_ATOMS,
    _MP4_BPM_ATOM,
    _MP4_TRACKNUM_ATOM,
    TAG_EXTS,
    _MP4Backend,
)


class FixedRunner(FfmpegRunner):
    def binary(self):
        return "/opt/ff/bin/ffmpeg"


class FakeMP4Backend(_MP4Backend):
    def __init__(self, audio=None):
        self.audio = {} if audio is None else audio
        self.saves = 0

    def _open(self, path):
        return self.audio

    def _save(self, audio):
        self.saves += 1


class FfmpegCommandTests(unittest.TestCase):
    def test_write_job_prefix(self):
        self.assertEqual(FixedRunner().command("-i", "a.wav"),
                         ["/opt/ff/bin/ffmpeg", "-y", "-hide_banner", "-loglevel", "error", "-i", "a.wav"])

    def test_read_job_prefix(self):
        self.assertEqual(FixedRunner().command("-nostats", "-i", "a.wav", write=False),
                         ["/opt/ff/bin/ffmpeg", "-hide_banner", "-nostats", "-i", "a.wav"])

    def test_ffprobe_sits_beside_ffmpeg(self):
        self.assertEqual(FixedRunner().ffprobe(), "/opt/ff/bin/ffprobe")


class DropTrailingTests(unittest.TestCase):
    def test_drops_until_empty_by_default(self):
        self.assertEqual(drop_trailing(["Extended"], EDITION_WORDS), [])

    def test_keep_leaves_last_word(self):
        self.assertEqual(drop_trailing(["Extended", "Radio"], EDITION_WORDS, keep=1), ["Extended"])

    def test_stops_at_other_word(self):
        self.assertEqual(drop_trailing(["HAAi", "Extended", "Remix"], REMIX_KINDS + EDITION_WORDS), ["HAAi"])

    def test_input_untouched(self):
        words = ["A", "Radio"]
        drop_trailing(words, EDITION_WORDS)
        self.assertEqual(words, ["A", "Radio"])


class TagExtsTests(unittest.TestCase):
    def test_members(self):
        self.assertEqual(set(TAG_EXTS), {".mp3", ".m4a", ".wav", ".mp4", ".aac", ".aif", ".aiff"})


class Mp4ReadFrameTests(unittest.TestCase):
    def test_artist_and_title_are_stripped(self):
        backend = FakeMP4Backend({_MP4_ATOMS["artist"]: [" Romy "], _MP4_ATOMS["title"]: ["  "]})
        self.assertEqual(backend.read_artist("/m/a.m4a"), "Romy")
        self.assertIsNone(backend.read_title("/m/a.m4a"))

    def test_read_frame_keeps_raw_text(self):
        backend = FakeMP4Backend({_MP4_ATOMS["album"]: [" Lp "], _MP4_TRACKNUM_ATOM: [(5, 12)]})
        self.assertEqual(backend.read_frame("/m/a.m4a", "album"), " Lp ")
        self.assertEqual(backend.read_frame("/m/a.m4a", "tracknum"), "5/12")
        self.assertIsNone(backend.read_frame("/m/a.m4a", "nope"))


class Mp4SetTagTests(unittest.TestCase):
    def _set(self, backend, frame, value):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            backend.set_tag("/m/a.m4a", frame, value)
        return out.getvalue()

    def test_unknown_frame_logs_and_skips_save(self):
        backend = FakeMP4Backend()
        self.assertEqual(self._set(backend, "nope", "x"), "ERROR: unknown frame nope\n")
        self.assertEqual(backend.saves, 0)

    def test_bad_int_logs_and_skips_save(self):
        backend = FakeMP4Backend({_MP4_BPM_ATOM: [124]})
        self.assertEqual(self._set(backend, "bpm", "fast"), "ERROR: bpm expects int\n")
        self.assertEqual(backend.audio[_MP4_BPM_ATOM], [124])
        self.assertEqual(backend.saves, 0)

    def test_empty_value_removes(self):
        backend = FakeMP4Backend({_MP4_BPM_ATOM: [124]})
        self._set(backend, "bpm", "")
        self.assertNotIn(_MP4_BPM_ATOM, backend.audio)
        self.assertEqual(backend.saves, 1)


if __name__ == "__main__":
    unittest.main()
