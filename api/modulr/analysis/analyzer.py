"""analyzer

Combines tempo and key detection into a single track analysis.
"""

from ..theory.constants import MUSICAL
from .bpm import (
    BPMDetector,
    EssentiaBPMDetector,
    FallbackBPMDetector,
    LibrosaBPMDetector,
    MadmomBPMDetector,
)
from .key import (
    EssentiaKeyDetector,
    FallbackKeyDetector,
    KeyDetector,
    LibrosaKeyDetector,
    MadmomKeyDetector,
)


class TrackAnalyzer:

    DJ_MIN_BPM = 100
    DJ_MAX_BPM = 175

    def __init__(self, bpm_detector: BPMDetector, key_detector: KeyDetector):
        self._bpm_detector = bpm_detector
        self._key_detector = key_detector

    def analyze(self, path):
        audio = self._preload(path)
        bpm = self._clamp_bpm(self._bpm_detector.detect(path, audio=audio))
        pc, mode = self._key_detector.detect(path, audio=audio)
        return MUSICAL[(pc, mode)], bpm

    @staticmethod
    def _preload(path):
        try:
            from .audio import load_essentia
            return load_essentia(path)
        except (ImportError, OSError, RuntimeError, ValueError):
            return None

    @classmethod
    def _clamp_bpm(cls, bpm):
        while bpm < cls.DJ_MIN_BPM:
            bpm *= 2
        while bpm > cls.DJ_MAX_BPM:
            bpm /= 2
        return round(bpm)


def default_analyzer() -> TrackAnalyzer:
    bpm = FallbackBPMDetector(
        EssentiaBPMDetector(),
        FallbackBPMDetector(MadmomBPMDetector(), LibrosaBPMDetector()),
    )
    key = FallbackKeyDetector(
        EssentiaKeyDetector(),
        FallbackKeyDetector(MadmomKeyDetector(), LibrosaKeyDetector()),
    )
    return TrackAnalyzer(bpm, key)
