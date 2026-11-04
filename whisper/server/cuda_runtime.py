"""Find optional NVIDIA wheel DLLs without modifying system PATH/settings."""
import os
from pathlib import Path
import sys

_handles = []


def configure_windows_cuda():
    if sys.platform != 'win32' or _handles:
        return
    root = Path(sys.prefix) / 'Lib' / 'site-packages' / 'nvidia'
    paths = [root / name / 'bin' for name in ('cublas', 'cudnn', 'cuda_runtime')]
    paths = [p for p in paths if p.is_dir()]
    for path in paths:
        _handles.append(os.add_dll_directory(str(path)))
    if paths:
        # CTranslate2 also uses LoadLibrary; apply only to this process.
        os.environ['PATH'] = os.pathsep.join(map(str, paths)) + os.pathsep + os.environ.get('PATH', '')
