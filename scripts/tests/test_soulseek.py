"""Pure-function tests for modulr.soulseek.serialise (no network, no aioslsk).
Run from project root:  python3 -m unittest scripts.tests.test_soulseek
"""
import enum
import os
import sys
import unittest
from types import SimpleNamespace as NS

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir))

from modulr.soulseek.serialise import (
    ATTR_BIT_DEPTH,
    ATTR_BITRATE,
    ATTR_DURATION,
    ATTR_SAMPLE_RATE,
    ATTR_VBR,
    basename,
    file_dict,
    queue_key,
    result_dict,
    transfer_dict,
    transfer_id,
)


class State(enum.Enum):
    DOWNLOADING = 5
    COMPLETE = 7


def attr(key, value):
    return NS(key=key, value=value)


def file_data(name, ext="mp3", size=1000, attrs=()):
    return NS(filename=name, filesize=size, extension=ext,
              attributes=None if attrs is None else list(attrs))


class BasenameTests(unittest.TestCase):
    def test_backslash_path(self):
        self.assertEqual(basename("@@abc\\Music\\Artist\\01 Track.mp3"), "01 Track.mp3")

    def test_forward_slash_path(self):
        self.assertEqual(basename("music/artist/track.flac"), "track.flac")

    def test_bare_name(self):
        self.assertEqual(basename("track.mp3"), "track.mp3")


class FileDictTests(unittest.TestCase):
    def test_mp3_attributes(self):
        d = file_dict(file_data("a\\b\\Track.mp3", attrs=[
            attr(ATTR_BITRATE, 320), attr(ATTR_DURATION, 245), attr(ATTR_VBR, 0),
        ]))
        self.assertEqual(d["name"], "Track.mp3")
        self.assertEqual(d["ext"], "mp3")
        self.assertEqual(d["bitrate"], 320)
        self.assertEqual(d["duration"], 245)
        self.assertIs(d["vbr"], False)
        self.assertIsNone(d["sample_rate"])

    def test_lossless_attributes(self):
        d = file_data("x\\Track.FLAC", ext="FLAC", attrs=[
            attr(ATTR_SAMPLE_RATE, 44100), attr(ATTR_BIT_DEPTH, 16),
        ])
        out = file_dict(d)
        self.assertEqual(out["ext"], "flac")
        self.assertEqual(out["sample_rate"], 44100)
        self.assertEqual(out["bit_depth"], 16)
        self.assertIsNone(out["bitrate"])
        self.assertIsNone(out["vbr"])

    def test_missing_extension_falls_back_to_name(self):
        self.assertEqual(file_dict(file_data("x\\Track.wav", ext=""))["ext"], "wav")

    def test_no_attributes(self):
        out = file_dict(file_data("Track.mp3", attrs=None))
        self.assertIsNone(out["bitrate"])


class ResultDictTests(unittest.TestCase):
    def test_shape(self):
        result = NS(username="dj", has_free_slots=1, avg_speed=500, queue_size=3,
                    shared_items=[file_data("a.mp3"), file_data("b.mp3")])
        out = result_dict(42, result)
        self.assertEqual(out["event"], "result")
        self.assertEqual(out["ticket"], 42)
        self.assertIs(out["free_slot"], True)
        self.assertEqual([f["name"] for f in out["files"]], ["a.mp3", "b.mp3"])


class TransferDictTests(unittest.TestCase):
    def transfer(self, **kw):
        base = {"username": "dj", "remote_path": "m\\t.mp3", "filesize": 2000,
                "local_path": None, "fail_reason": None, "abort_reason": None}
        base.update(kw)
        return NS(**base)

    def test_progress(self):
        out = transfer_dict(self.transfer(), State.DOWNLOADING, 500, 1.5)
        self.assertEqual(out["id"], transfer_id("dj", "m\\t.mp3"))
        self.assertEqual(out["state"], "downloading")
        self.assertEqual(out["bytes"], 500)
        self.assertEqual(out["name"], "t.mp3")

    def test_reason_prefers_fail(self):
        t = self.transfer(fail_reason="refused", abort_reason="x")
        self.assertEqual(transfer_dict(t, State.COMPLETE, 0, 0)["reason"], "refused")

    def test_queue_fields_default_when_absent(self):
        out = transfer_dict(self.transfer(), State.DOWNLOADING, 0, 0)
        self.assertIs(out["remote_queued"], False)
        self.assertIsNone(out["place"])

    def test_queue_fields_from_transfer(self):
        t = self.transfer(remotely_queued=True, place_in_queue=6709)
        out = transfer_dict(t, State.DOWNLOADING, 0, 0)
        self.assertIs(out["remote_queued"], True)
        self.assertEqual(out["place"], 6709)

    def test_queue_key_changes_with_place(self):
        a = queue_key(self.transfer(remotely_queued=True, place_in_queue=10))
        b = queue_key(self.transfer(remotely_queued=True, place_in_queue=9))
        self.assertNotEqual(a, b)
        self.assertEqual(a, queue_key(self.transfer(remotely_queued=True, place_in_queue=10)))

    def test_id_distinguishes_users(self):
        self.assertNotEqual(transfer_id("a", "p"), transfer_id("b", "p"))


if __name__ == "__main__":
    unittest.main()
