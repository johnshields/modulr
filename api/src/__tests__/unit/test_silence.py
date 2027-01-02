"""test_silence

Checks silence detection and trimming at the ends of a file.
"""

import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from io import StringIO
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), os.pardir, os.pardir))

from mastering.silence import EDGES_MARKER, SilenceTrimmer


def detect_output(duration, silences):
    lines = [f"  Duration: 00:{int(duration // 60):02d}:{duration % 60:05.2f}, bitrate: 1411 kb/s"]
    for start, end in silences:
        lines.append(f"[silencedetect @ 0x1] silence_start: {start}")
        if end is not None:
            lines.append(f"[silencedetect @ 0x1] silence_end: {end} | silence_duration: {end - start}")
    return "\n".join(lines).encode()


class FakeFfmpeg:
    def __init__(self, fails=False):
        self.fails = fails
        self.spans = []

    def command(self, *args, write=True):
        return ["ffmpeg", *args]

    def trim_span(self, src, start, end, codec):
        self.spans.append((start, end))
        if self.fails:
            return None, "boom"
        out = src + ".trimmed"
        with open(out, "w", encoding="utf-8") as f:
            f.write("trimmed")
        return out, None


class EdgeTests(unittest.TestCase):
    def run_trimmer(self, call, duration, silences, fails=False):
        ffmpeg = FakeFfmpeg(fails)
        trimmer = SilenceTrimmer(ffmpeg)
        detected = SimpleNamespace(stderr=detect_output(duration, silences))
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "mix.wav")
            with open(path, "w", encoding="utf-8") as f:
                f.write("original")
            out = StringIO()
            with mock.patch("mastering.silence.subprocess.run", return_value=detected), redirect_stdout(out):
                result = call(trimmer, path)
            with open(path, encoding="utf-8") as f:
                content = f.read()
        lines = [line for line in out.getvalue().splitlines() if line.startswith(EDGES_MARKER)]
        payload = json.loads(lines[-1][len(EDGES_MARKER):]) if lines else None
        return result, payload, content, ffmpeg.spans

    def test_reports_silence_at_both_ends(self):
        _, payload, _, _ = self.run_trimmer(SilenceTrimmer.report_edges, 600.0, [(0, 6.0), (590.0, None)])
        self.assertEqual(payload, {"start": 5.5, "end": 9.5})

    def test_pause_inside_the_mix_is_not_an_edge(self):
        _, payload, _, _ = self.run_trimmer(SilenceTrimmer.report_edges, 600.0, [(200.0, 230.0)])
        self.assertEqual(payload, {"start": 0.0, "end": 0.0})

    def test_silent_file_is_left_whole(self):
        _, payload, content, spans = self.run_trimmer(SilenceTrimmer.trim_edges, 60.0, [(0, None)])
        self.assertEqual(payload, {"start": 0.0, "end": 0.0})
        self.assertEqual((content, spans), ("original", []))

    def test_trim_keeps_the_pause_and_cuts_both_ends(self):
        silences = [(0, 6.0), (200.0, 230.0), (590.0, 600.0)]
        _, payload, content, spans = self.run_trimmer(SilenceTrimmer.trim_edges, 600.0, silences)
        self.assertEqual(spans, [(5.5, 590.5)])
        self.assertEqual(payload, {"start": 5.5, "end": 9.5})
        self.assertEqual(content, "trimmed")

    def test_failed_trim_keeps_the_original(self):
        _, payload, content, _ = self.run_trimmer(SilenceTrimmer.trim_edges, 600.0, [(0, 6.0)], fails=True)
        self.assertEqual(payload, {"error": "boom"})
        self.assertEqual(content, "original")

    def test_track_trim_still_needs_a_long_tail(self):
        _, _, content, spans = self.run_trimmer(SilenceTrimmer.trim_one, 600.0, [(0, 6.0), (595.0, None)])
        self.assertEqual((content, spans), ("original", []))


if __name__ == "__main__":
    unittest.main()
