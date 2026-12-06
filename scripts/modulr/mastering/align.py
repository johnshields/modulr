"""How far a converted file's audio sits from its source.

rekordbox decodes MP3s without honouring the LAME gapless header, so a
conversion shifts the audio by the encoder delay. Measuring it lets cues and
the beatgrid follow the file (rekordbox/writer.py). Both files are decoded
the same way here, so the result matches what rekordbox hears when the MP3
carries no gapless header (ConvertPipeline writes none).
"""
import subprocess

import numpy as np

# Seconds of audio compared from the start; long enough to pass an intro.
WINDOW_SECONDS = 60
# A conversion pads the end by a few frames; a different edit is far longer.
MAX_LENGTH_DIFF_SECONDS = 0.25
# Normalised correlation a true copy reaches; a different track stays well below.
MIN_MATCH = 0.9


def _decode(ffmpeg, path, rate):
    out = subprocess.run(
        [ffmpeg, "-v", "error", "-i", path, "-t", str(WINDOW_SECONDS),
         "-ac", "1", "-ar", str(rate), "-f", "f32le", "-"],
        capture_output=True, check=True).stdout
    return np.frombuffer(out, dtype=np.float32)


def _probe(ffprobe, path, entry):
    out = subprocess.run(
        [ffprobe, "-v", "error", "-select_streams", "a:0", "-show_entries", entry,
         "-of", "csv=p=0", path], capture_output=True, text=True, check=True).stdout
    return float(out.strip().split(",")[0])


def offset_samples(source, converted):
    """(lag, match): how many samples later `converted` starts, and how alike
    the two signals are at that lag, 0 to 1."""
    n = 1 << int(np.ceil(np.log2(len(source) + len(converted))))
    corr = np.fft.irfft(np.fft.rfft(converted, n) * np.conj(np.fft.rfft(source, n)), n)
    lag = int(np.argmax(corr))
    if lag > n // 2:
        lag -= n
    a = source[max(0, -lag):]
    b = converted[max(0, lag):]
    length = min(len(a), len(b))
    if length == 0:
        return lag, 0.0
    a, b = a[:length], b[:length]
    norm = float(np.sqrt(np.dot(a, a) * np.dot(b, b)))
    return lag, float(np.dot(a, b)) / norm if norm else 0.0


def measure(source, converted, ffmpeg="ffmpeg", ffprobe="ffprobe"):
    """Offset of `converted` against `source` in milliseconds, or None when
    the two are not the same audio (different length or too little match)."""
    try:
        length_diff = abs(_probe(ffprobe, source, "format=duration")
                          - _probe(ffprobe, converted, "format=duration"))
        if length_diff > MAX_LENGTH_DIFF_SECONDS:
            return None
        rate = int(_probe(ffprobe, source, "stream=sample_rate"))
        lag, match = offset_samples(_decode(ffmpeg, source, rate), _decode(ffmpeg, converted, rate))
    except (OSError, subprocess.CalledProcessError, ValueError):
        return None
    if match < MIN_MATCH:
        return None
    return round(lag * 1000 / rate, 2)
