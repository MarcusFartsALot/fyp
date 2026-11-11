"""Bounded PCM windows with timestamp commits and replaceable provisional text.

Whisper is not a streaming model. Words behind the overlap horizon are committed;
the trailing hypothesis is replaced on every inference. A timestamp watermark
and matching boundary tokens suppress re-emission of overlap. Boundary quality
and multilingual accuracy still need physical microphone evaluation.
"""
import re
import numpy as np

from .config import Settings
from .engine import Prediction, Word

SAMPLE_RATE = 16000
BYTES_PER_SECOND = SAMPLE_RATE * 2


def token(text: str) -> str:
    return re.sub(r'[^\w]', '', text.casefold())


class RollingTranscript:
    def __init__(self, settings: Settings, language: str):
        self.settings = settings
        self.language = language
        self.buffer = bytearray()
        self.offset_samples = 0
        self.total_samples = 0
        self.last_inference_samples = 0
        self.watermark = 0.0
        self.segment_id = 0
        self.parts: list[str] = []
        self.recent: list[Word] = []

    @property
    def duration(self):
        return self.total_samples / SAMPLE_RATE

    @property
    def transcript(self):
        return ''.join(self.parts).strip()

    def append(self, data: bytes):
        if len(data) % 2:
            raise ValueError('PCM frames must contain complete 16-bit samples')
        if len(self.buffer) + len(data) > int((self.settings.window + 2) * BYTES_PER_SECOND):
            raise ValueError('Audio window exceeded its limit')
        self.buffer.extend(data)
        self.total_samples += len(data) // 2

    def ready(self):
        # Offer one early, replaceable preview before the first full pass.
        minimum = min(2.0 if self.last_inference_samples == 0 else 4.0, self.settings.window)
        return (self.duration >= minimum and
                self.total_samples - self.last_inference_samples >= self.settings.interval * SAMPLE_RATE)

    def audio(self):
        return np.frombuffer(bytes(self.buffer), dtype='<i2').astype(np.float32) / 32768.0

    def apply(self, prediction: Prediction, final=False):
        offset = self.offset_samples / SAMPLE_RATE
        end = self.duration
        horizon = end if final else max(self.watermark, end - self.settings.overlap)
        preview_only = not final and end < min(4.0, self.settings.window)
        if preview_only:
            horizon = -1
        words = [Word(w.text, max(offset, w.start + offset), min(end, w.end + offset))
                 for w in prediction.words if w.text.strip() and w.end >= w.start]
        # Match an already committed suffix only within its timestamp region.
        # Never globally deduplicate words: "very very" is legitimate speech.
        words = [w for w in words if w.end > self.watermark + 0.03]
        # A shifted window can retokenize a committed compound: "datasets"
        # becomes "data sets". The first fragment falls behind the watermark,
        # but its suffix may extend slightly past it. Suppress that overlapping
        # suffix only; a genuinely subsequent "sets" must remain.
        if self.recent and words:
            previous, suffix = token(self.recent[-1].text), token(words[0].text)
            if (words[0].start < self.watermark - 0.03 and
                    3 <= len(suffix) < len(previous) and previous.endswith(suffix)):
                words = words[1:]
        for count in range(min(len(self.recent), len(words), 12), 0, -1):
            if ([token(w.text) for w in self.recent[-count:]] ==
                    [token(w.text) for w in words[:count]] and
                    words[count - 1].start < self.watermark - 0.03):
                words = words[count:]
                break
        committed = [w for w in words if w.end <= horizon]
        provisional = [w for w in words if w.end > horizon]
        events = []
        if not preview_only:
            self.language = prediction.language or self.language
        if committed:
            segment_start = max(self.watermark, committed[0].start)
            text = ''.join(w.text for w in committed)
            self.parts.append(text)
            self.segment_id += 1
            self.watermark = committed[-1].end
            self.recent = (self.recent + committed)[-12:]
            events.append(dict(type='segment_final', segment_id=self.segment_id,
                               text=text, language=self.language,
                               start=segment_start, end=committed[-1].end))
        events.append(dict(type='partial', text=''.join(w.text for w in provisional),
                           language=self.language,
                           start=provisional[0].start if provisional else end, end=end))
        # Retain at most the configured window. Keep boundary context whenever
        # possible; inference cadence is <= 2s and incoming chunks are <= 1s.
        keep_from = max(0.0, end - self.settings.window + self.settings.interval)
        if provisional:
            keep_from = min(keep_from, max(0.0, provisional[0].start - 0.2))
        # The hard bound also handles pathological model timestamps.
        keep_from = max(keep_from, end - self.settings.window)
        remove = max(0, int(keep_from * SAMPLE_RATE) - self.offset_samples)
        del self.buffer[:remove * 2]
        self.offset_samples += remove
        self.last_inference_samples = self.total_samples
        events.append(dict(type='metrics', inference_ms=round(prediction.inference_ms, 2),
                           audio_seconds=end, buffer_seconds=len(self.buffer) / BYTES_PER_SECOND))
        return events
