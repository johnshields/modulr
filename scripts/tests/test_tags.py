"""Tag writes on the MP4 backend, without a real file.
Run from project root:  python3 -m unittest scripts.tests.test_tags
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.metadata.tags import _MP4_BPM_ATOM, _MP4Backend


class FakeMP4Backend(_MP4Backend):
    def __init__(self):
        self.audio = {}

    def _open(self, path):
        return self.audio

    def _save(self, audio):
        pass


class Mp4BpmTests(unittest.TestCase):
    def test_set_tags_rounds_decimal_bpm_like_set_tag(self):
        many, one = FakeMP4Backend(), FakeMP4Backend()
        many.set_tags("/m/a.m4a", {"bpm": "127.5"})
        one.set_tag("/m/a.m4a", "bpm", "127.5")
        self.assertEqual(many.audio[_MP4_BPM_ATOM], [128])
        self.assertEqual(many.audio, one.audio)

    def test_whole_and_bad_values(self):
        backend = FakeMP4Backend()
        backend.set_tags("/m/a.m4a", {"bpm": 124})
        self.assertEqual(backend.audio[_MP4_BPM_ATOM], [124])
        backend.set_tags("/m/a.m4a", {"bpm": "fast"})
        self.assertEqual(backend.audio[_MP4_BPM_ATOM], [124])


if __name__ == "__main__":
    unittest.main()
