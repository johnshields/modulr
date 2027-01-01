"""fakes

Provides audio fixtures and in-memory tag backends.
"""

import os
import wave

from modulr.metadata.tags import _MP4Backend

SAMPLE_RATE, CHANNELS, SAMPLE_BYTES = 44100, 2, 2


def write_wav(folder, name):
    path = os.path.join(folder, name)
    with wave.open(path, "wb") as f:
        f.setnchannels(CHANNELS)
        f.setsampwidth(SAMPLE_BYTES)
        f.setframerate(SAMPLE_RATE)
        f.writeframes(bytes(SAMPLE_RATE * CHANNELS * SAMPLE_BYTES))
    return path


class FakeMP4Backend(_MP4Backend):
    def __init__(self, audio=None):
        self.audio = {} if audio is None else audio
        self.saves = 0

    def _open(self, path):
        return self.audio

    def _save(self, audio):
        self.saves += 1
