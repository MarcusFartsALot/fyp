param([string]$BindAddress = '127.0.0.1', [int]$Port = 8000)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    if (-not (Test-Path -LiteralPath '.venv\Scripts\python.exe')) {
        throw 'Create .venv and install requirements.txt first. See README.md.'
    }
    & '.\.venv\Scripts\python.exe' -m uvicorn server.app:app --host $BindAddress --port $Port --workers 1 --ws-max-size 65536 --ws-max-queue 16
    if ($LASTEXITCODE -ne 0) { throw "Whisper exited with code $LASTEXITCODE" }
} finally { Pop-Location }
