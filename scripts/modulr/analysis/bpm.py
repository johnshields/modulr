"""bpm

Detects tempo with fallback analysis engines.
"""

import logging
from abc import ABC, abstractmethod


class BPMDetector(ABC):
    @abstractmethod
    def detect(self, path: str, audio=None) -> float:
        pass


class EssentiaBPMDetector(BPMDetector):

    def detect(self, path, audio=None):
        import essentia.standard as es

        from .audio import load_essentia
        if audio is None:
            audio = load_essentia(path)
        bpm, _beats, _conf, _, _ = es.RhythmExtractor2013(method="multifeature")(audio)
        if bpm <= 0:
            raise RuntimeError("essentia: no tempo")
        return float(bpm)


class MadmomBPMDetector(BPMDetector):

    def __init__(self, min_bpm=55, max_bpm=220, fps=100,
                 transition_lambda=100, num_tempi=60):
        self.min_bpm = min_bpm
        self.max_bpm = max_bpm
        self.fps = fps
        self.transition_lambda = transition_lambda
        self.num_tempi = num_tempi

    def detect(self, path, audio=None):
        import numpy as np
        from madmom.features.beats import (
            DBNBeatTrackingProcessor,
            RNNBeatProcessor,
        )
        proc = DBNBeatTrackingProcessor(
            min_bpm=self.min_bpm, max_bpm=self.max_bpm, fps=self.fps,
            transition_lambda=self.transition_lambda, num_tempi=self.num_tempi,
        )
        beats = proc(RNNBeatProcessor()(path))
        if len(beats) < 2:
            raise RuntimeError("madmom: too few beats")
        return 60.0 / float(np.median(np.diff(beats)))


class LibrosaBPMDetector(BPMDetector):

    def detect(self, path, audio=None):
        import librosa
        import numpy as np
        y, sr = librosa.load(path, sr=22050, mono=True, duration=180)
        tempo, _ = librosa.beat.beat_track(y=y, sr=sr)
        return float(np.atleast_1d(tempo)[0])


class FallbackBPMDetector(BPMDetector):

    def __init__(self, primary: BPMDetector, fallback: BPMDetector):
        self.primary = primary
        self.fallback = fallback

    def detect(self, path, audio=None):
        try:
            return self.primary.detect(path, audio=audio)
        except Exception:
            logging.getLogger(__name__).debug("Primary BPM detector failed", exc_info=True)
            return self.fallback.detect(path, audio=audio)
