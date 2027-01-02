"""silence

Detects and trims silence at the ends of a file.
"""

import os
import re
import shutil
import subprocess
from contextlib import suppress
from typing import ClassVar

from utils.logger import emit, log, log_error, log_progress

from .ffmpeg import FfmpegRunner, err_excerpt

EDGES_MARKER = "SILENT_EDGES: "


class SilenceTrimmer:
    THRESHOLD_DB = -50
    DETECT_MIN = 2.0
    MIN_TRAILING = 10.0
    KEEP_HEAD = 0.5
    KEEP_TAIL = 0.5
    EDGE_SLACK = 1.0
    # A stream-copied FLAC keeps the length of the uncut file in its header.
    REENCODED: ClassVar[dict[str, str]] = {".flac": "flac"}

    def __init__(self, ffmpeg: FfmpegRunner | None = None):
        self._ff = ffmpeg or FfmpegRunner()

    def trim_one(self, path, idx=None, total=None):
        name = os.path.basename(path)
        if idx is not None:
            log_progress(idx, total, name)
        info = self._analyze(path)
        if info is None:
            log_error(f"{name}: analysis failed")
            return
        duration, _, trailing_start = info
        if trailing_start is None:
            log(f"SKIP: {name} (no trailing silence)")
            return
        trailing = duration - trailing_start
        if trailing < self.MIN_TRAILING:
            log(f"SKIP: {name} (tail {trailing:.1f}s < {int(self.MIN_TRAILING)}s)")
            return
        out, err = self._ff.trim_tail(path, trailing_start + self.KEEP_TAIL)
        if out is None:
            log_error(f"{name}: {err_excerpt(err)}")
            return
        shutil.move(out, path)
        log(f"TRIMMED: {name} (-{trailing:.1f}s)")

    def edges(self, path):
        info = self._analyze(path)
        if info is None:
            return None
        duration, leading_end, trailing_start = info
        if trailing_start is not None and trailing_start <= self.EDGE_SLACK:
            return duration, 0.0, duration
        start = max(0.0, leading_end - self.KEEP_HEAD) if leading_end is not None else 0.0
        end = min(duration, trailing_start + self.KEEP_TAIL) if trailing_start is not None else duration
        return duration, start, end

    def report_edges(self, path):
        found = self.edges(path)
        if found is None:
            emit(EDGES_MARKER, {"error": "analysis failed"})
            return
        duration, start, end = found
        emit(EDGES_MARKER, {"start": round(start, 3), "end": round(duration - end, 3)})

    def trim_edges(self, path):
        found = self.edges(path)
        if found is None:
            emit(EDGES_MARKER, {"error": "analysis failed"})
            return
        duration, start, end = found
        if start <= 0 and end >= duration:
            emit(EDGES_MARKER, {"start": 0.0, "end": 0.0})
            return
        codec = self.REENCODED.get(os.path.splitext(path)[1].lower(), "copy")
        out, err = self._ff.trim_span(path, start, end, codec)
        if out is None:
            emit(EDGES_MARKER, {"error": err_excerpt(err)})
            return
        staged = os.path.join(os.path.dirname(path), f".{os.path.basename(path)}.trim")
        try:
            shutil.move(out, staged)
            shutil.copymode(path, staged)
            os.replace(staged, path)
        except OSError as exc:
            for leftover in (out, staged):
                with suppress(OSError):
                    os.unlink(leftover)
            emit(EDGES_MARKER, {"error": str(exc)})
            return
        emit(EDGES_MARKER, {"start": round(start, 3), "end": round(duration - end, 3)})

    def _analyze(self, path):
        cmd = self._ff.command("-i", path,
                               "-af", f"silencedetect=noise={self.THRESHOLD_DB}dB:d={self.DETECT_MIN}",
                               "-f", "null", "-", write=False)
        proc = subprocess.run(cmd, capture_output=True, check=False)
        text = proc.stderr.decode("utf-8", errors="ignore")
        duration = self._parse_duration(text)
        if duration is None:
            return None
        starts = [float(x) for x in re.findall(r"silence_start:\s*(-?[0-9.]+)", text)]
        ends = [float(x) for x in re.findall(r"silence_end:\s*([0-9.]+)", text)]
        leading_end = ends[0] if starts and ends and starts[0] <= self.EDGE_SLACK else None
        reaches_end = starts and (len(starts) > len(ends) or ends[-1] >= duration - self.EDGE_SLACK)
        return duration, leading_end, starts[-1] if reaches_end else None

    @staticmethod
    def _parse_duration(text):
        m = re.search(r"Duration:\s*(\d+):(\d+):(\d+\.\d+)", text)
        if not m:
            return None
        return int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3))
