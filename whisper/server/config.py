from dataclasses import dataclass
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


@dataclass(frozen=True)
class Settings:
    model: str = 'small'
    device: str = 'cuda'
    compute_type: str = 'float16'
    model_dir: str = str(ROOT / 'models')
    window: float = 5.0
    interval: float = 1.5
    overlap: float = 1.5
    max_queued_seconds: float = 15.0
    token: str = ''
    summary_url: str = ''

    def __post_init__(self):
        if not (0.25 <= self.interval <= 2 and 0.5 <= self.overlap < self.window <= 15):
            raise ValueError('Invalid audio window, interval or overlap configuration')

    @classmethod
    def from_env(cls):
        from dotenv import load_dotenv
        load_dotenv(ROOT / '.env')
        model_dir = Path(os.getenv('WHISPER_MODEL_DIR', 'models'))
        if not model_dir.is_absolute():
            model_dir = ROOT / model_dir
        return cls(
            model=os.getenv('WHISPER_MODEL', 'small'),
            device=os.getenv('WHISPER_DEVICE', 'cuda'),
            compute_type=os.getenv('WHISPER_COMPUTE_TYPE', 'float16'),
            model_dir=str(model_dir),
            window=float(os.getenv('WHISPER_WINDOW_SECONDS', '5')),
            interval=float(os.getenv('WHISPER_INTERVAL_SECONDS', '1.5')),
            overlap=float(os.getenv('WHISPER_OVERLAP_SECONDS', '1.5')),
            token=os.getenv('WHISPER_API_TOKEN', ''),
            summary_url=os.getenv('SUMMARY_URL', ''),
        )
