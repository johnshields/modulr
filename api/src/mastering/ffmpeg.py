"""ffmpeg

Builds FFmpeg commands and reads volume measurements.
"""

import os
import shutil
import subprocess
import tempfile
from contextlib import suppress
from typing import ClassVar

from utils.logger import log_done, log_error

ERR_EXCERPT_CHARS = 200


def err_excerpt(err):
    return (err or "")[:ERR_EXCERPT_CHARS]


class FfmpegRunner:

    SEARCH_PATHS = (
        "/opt/homebrew/bin/ffmpeg",
        "/usr/local/bin/ffmpeg",
        "/usr/bin/ffmpeg",
    )

    EXT_TO_CODEC: ClassVar[dict[str, str]] = {
        "mp3": "libmp3lame",
        "m4a": "aac",
        "aac": "aac",
        "wav": "pcm_s16le",
    }

    def __init__(self):
        self._cached_bin = None

    def binary(self):
        if self._cached_bin:
            return self._cached_bin
        if found := shutil.which("ffmpeg"):
            self._cached_bin = found
            return found
        for p in self.SEARCH_PATHS:
            if os.path.exists(p):
                self._cached_bin = p
                return p
        raise FileNotFoundError("ffmpeg not found. Install via `brew install ffmpeg`.")

    def ffprobe(self):
        return os.path.join(os.path.dirname(self.binary()), "ffprobe")

    def command(self, *args, write=True):
        if write:
            return [self.binary(), "-y", "-hide_banner", "-loglevel", "error", *args]
        return [self.binary(), "-hide_banner", *args]

    @staticmethod
    def _temp_like(src):
        with tempfile.NamedTemporaryFile(suffix=os.path.splitext(src)[1].lower(), delete=False) as tmp:
            return tmp.name

    @staticmethod
    def _run_to(cmd, out):
        proc = subprocess.run(cmd, stderr=subprocess.PIPE, check=False)
        if proc.returncode != 0:
            with suppress(OSError):
                os.unlink(out)
            return proc.stderr.decode("utf-8", errors="ignore")
        return None

    def available(self):
        try:
            self.binary()
        except FileNotFoundError as e:
            log_error(str(e)); log_done()
            return False
        return True

    def codec_for(self, path):
        ext = os.path.splitext(path)[1].lower().lstrip(".")
        return self.EXT_TO_CODEC.get(ext, "copy")

    def encode(self, src, filter_chain):
        tmp = self._temp_like(src)
        ok, err = self.transcode(src, tmp, filters=filter_chain, quality="0")
        if not ok:
            return None, err
        return tmp, None

    def trim_tail(self, src, end_seconds):
        return self.trim_span(src, 0.0, end_seconds)

    def trim_span(self, src, start_seconds, end_seconds, codec="copy"):
        tmp = self._temp_like(src)
        seek = ["-ss", f"{start_seconds:.3f}"] if start_seconds > 0 else []
        cmd = self.command(*seek, "-i", src, "-t", f"{end_seconds - start_seconds:.3f}", "-c", codec,
                           "-map_metadata", "0", tmp)
        err = self._run_to(cmd, tmp)
        if err is not None:
            return None, err
        return tmp, None

    def transcode(self, src, dst, *, filters=None, codec=None, bitrate=None,
                  quality=None, extra_args=None):
        cmd = self.command("-i", src)
        if filters:
            cmd += ["-af", filters]
        cmd += ["-c:a", codec or self.codec_for(dst)]
        if bitrate:
            cmd += ["-b:a", bitrate]
        if quality is not None:
            cmd += ["-q:a", str(quality)]
        if extra_args:
            cmd += list(extra_args)
        cmd += ["-map_metadata", "0", "-id3v2_version", "3", dst]
        err = self._run_to(cmd, dst)
        if err is not None:
            return False, err
        return True, None


class VolumeMeter:

    def __init__(self, ffmpeg: FfmpegRunner):
        self._ffmpeg = ffmpeg

    def measure(self, path):
        proc = subprocess.run(
            self._ffmpeg.command("-nostats", "-i", path, "-af", "volumedetect",
                                 "-f", "null", "-", write=False),
            capture_output=True, check=False,
        )
        text = proc.stderr.decode("utf-8", errors="ignore")
        return self._parse(text)

    @staticmethod
    def _parse(text):
        mean = peak = None
        for line in text.splitlines():
            with suppress(IndexError, ValueError):
                if "mean_volume:" in line:
                    mean = float(line.partition("mean_volume:")[2].split()[0])
                elif "max_volume:" in line:
                    peak = float(line.partition("max_volume:")[2].split()[0])
        return mean, peak


class GainApplier:

    def __init__(self, ffmpeg: FfmpegRunner):
        self._ffmpeg = ffmpeg

    def apply(self, path, gain_db):
        out, _err = self._ffmpeg.encode(path, f"volume={gain_db}dB")
        if out is None:
            return False
        shutil.move(out, path)
        return True
