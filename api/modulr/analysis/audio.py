"""audio

Loads a shared mono buffer for Essentia detectors.
"""

def load_essentia(path, sample_rate=44100):
    import essentia
    essentia.log.infoActive = False
    essentia.log.warningActive = False
    import essentia.standard as es
    return es.MonoLoader(filename=path, sampleRate=sample_rate)()
