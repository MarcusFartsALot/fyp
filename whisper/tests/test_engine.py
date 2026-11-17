from types import SimpleNamespace

import numpy as np

from server.config import Settings
from server.engine import WhisperEngine


def test_live_and_final_decode_use_beam_search_by_default():
    calls = []
    class Model:
        def transcribe(self, audio, **options):
            calls.append(options)
            return iter([]), SimpleNamespace(language='en')
    engine = WhisperEngine(Settings())
    engine.model = Model()
    engine.transcribe(np.zeros(16000, dtype=np.float32), 'auto')
    engine.transcribe(np.zeros(16000, dtype=np.float32), 'en', final=True)
    assert [call['beam_size'] for call in calls] == [5, 5]
    assert all(call['temperature'] == 0 and call['vad_filter'] for call in calls)
    assert calls[0]['language'] is None

