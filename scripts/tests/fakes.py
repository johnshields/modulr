from modulr.metadata.tags import _MP4Backend


class FakeMP4Backend(_MP4Backend):
    def __init__(self, audio=None):
        self.audio = {} if audio is None else audio
        self.saves = 0

    def _open(self, path):
        return self.audio

    def _save(self, audio):
        self.saves += 1
