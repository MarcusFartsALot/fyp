from dataclasses import dataclass
from time import perf_counter
import numpy as np

from .config import Settings
from .cuda_runtime import configure_windows_cuda


@dataclass(frozen=True)
class Word:
    text: str
    start: float
    end: float


@dataclass(frozen=True)
class Prediction:
    words: list[Word]
    language: str
    inference_ms: float = 0


class WhisperEngine:
    def __init__(self, settings: Settings):
        self.settings = settings
        self.model = None
        self.error = None

    def load(self):
        if self.model is not None:
            return
        try:
            configure_windows_cuda()
            from faster_whisper import WhisperModel
            self.model = WhisperModel(
                self.settings.model, device=self.settings.device,
                compute_type=self.settings.compute_type,
                download_root=self.settings.model_dir,
            )
            # Exercise the CUDA libraries too: loading weights alone can succeed
            # even when cuBLAS/cuDNN DLLs needed for inference are missing.
            warmup, _ = self.model.transcribe(
                np.zeros(16000, dtype=np.float32), language='en', beam_size=1,
                vad_filter=False, condition_on_previous_text=False,
            )
            list(warmup)
            self.error = None
        except Exception:
            self.model = None
            self.error = ('Whisper could not load. Check model download, CUDA 12/cuDNN 9 '
                          'and available GPU memory; see the server terminal.')
            import logging
            logging.getLogger(__name__).exception('Whisper model loading failed')

    def transcribe(self, audio: np.ndarray, language: str, *, final=False) -> Prediction:
        if self.model is None:
            raise RuntimeError(self.error or 'Model is unavailable')
        started = perf_counter()
        segments, info = self.model.transcribe(
            audio, language=None if language == 'auto' else language,
            task='transcribe',
            beam_size=self.settings.final_beam_size if final else self.settings.beam_size,
            temperature=0.0, word_timestamps=True,
            vad_filter=True, vad_parameters={'min_silence_duration_ms': 500},
            condition_on_previous_text=False,
        )
        # Consume the lazy generator inside the worker thread, not the event loop.
        words = [Word(w.word, w.start, w.end) for s in segments for w in (s.words or [])]
        return Prediction(words, info.language, (perf_counter() - started) * 1000)
