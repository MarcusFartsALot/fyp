from dataclasses import dataclass
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


@dataclass(frozen=True)
class Settings:
    model: str = 'large-v3-turbo'
    device: str = 'cuda'
    compute_type: str = 'int8_float16'
    model_dir: str = str(ROOT / 'models')
    window: float = 5.0
    interval: float = 1.0
    overlap: float = 1.5
    first_preview: float = 1.0
    beam_size: int = 5
    final_beam_size: int = 5
    max_queued_seconds: float = 15.0
    ticket_secret: str = ''

    def __post_init__(self):
        if not (0.25 <= self.interval <= 2 and 0.5 <= self.overlap < self.window <= 15):
            raise ValueError('Invalid audio window, interval or overlap configuration')
        if not (0.5 <= self.first_preview <= self.window and
                1 <= self.beam_size <= 5 and 1 <= self.final_beam_size <= 5):
            raise ValueError('Invalid preview or beam configuration')

    @classmethod
    def from_env(cls):
        from dotenv import load_dotenv
        load_dotenv(ROOT / '.env')
        model_dir = Path(os.getenv('WHISPER_MODEL_DIR', 'models'))
        if not model_dir.is_absolute():
            model_dir = ROOT / model_dir
        return cls(
            model=os.getenv('WHISPER_MODEL', 'large-v3-turbo'),
            device=os.getenv('WHISPER_DEVICE', 'cuda'),
            compute_type=os.getenv('WHISPER_COMPUTE_TYPE', 'int8_float16'),
            model_dir=str(model_dir),
            window=float(os.getenv('WHISPER_WINDOW_SECONDS', '5')),
            interval=float(os.getenv('WHISPER_INTERVAL_SECONDS', '1')),
            overlap=float(os.getenv('WHISPER_OVERLAP_SECONDS', '1.5')),
            first_preview=float(os.getenv('WHISPER_FIRST_PREVIEW_SECONDS', '1')),
            beam_size=int(os.getenv('WHISPER_BEAM_SIZE', '5')),
            final_beam_size=int(os.getenv('WHISPER_FINAL_BEAM_SIZE', '5')),
            ticket_secret=os.getenv('WHISPER_TICKET_SECRET', ''),
        )
