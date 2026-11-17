param([int]$Port = 8001, [switch]$LocalOnly)
$ErrorActionPreference = 'Stop'
$previousSecret = $env:WHISPER_TICKET_SECRET
Push-Location $PSScriptRoot
try {
    if (!(Test-Path -LiteralPath '.venv/Scripts/python.exe' -PathType Leaf)) {
        throw 'Set up the BART Python environment using BART/README.md.'
    }
    $client = [Net.Sockets.TcpClient]::new()
    try {
        try { $client.Connect('127.0.0.1', $Port) }
        catch [Net.Sockets.SocketException] {
            if ($_.Exception.GetBaseException().SocketErrorCode -ne 'ConnectionRefused') { throw }
        }
        if ($client.Connected) {
            $schema = $null
            try { $schema = Invoke-RestMethod "http://127.0.0.1:$Port/openapi.json" -TimeoutSec 5 }
            catch { Write-Verbose 'The listener did not return a service description.' }
            if ($schema.info.title -eq 'BART notebook summarization' -and $schema.paths.'/summarize'.post) {
                if (!$schema.paths.'/comparison-judge'.post) {
                    throw "An older BART server is running. Stop it before starting this version."
                }
                Write-Host "BART is already running on port $Port."
                return
            }
            throw "Port $Port is in use by another service. Free the port before starting BART."
        }
    } finally { $client.Dispose() }
    $env:BART_PORT = "$Port"
    if ($LocalOnly) { $env:WHISPER_TICKET_SECRET = '' }
    if (-not $LocalOnly -and -not $env:WHISPER_TICKET_SECRET) {
        $config = if (Test-Path -LiteralPath '../whisper/.env') {
            Select-String -LiteralPath '../whisper/.env' -Pattern '^WHISPER_TICKET_SECRET=([A-Za-z0-9_-]{32,})$'
        }
        if (-not $config) {
            throw 'Phone access needs the audio host signing configuration. Use -LocalOnly to test on this PC, or have the configured audio host start BART.'
        }
        $env:WHISPER_TICKET_SECRET = $config.Matches[0].Groups[1].Value
    }
    if (-not $LocalOnly -and $env:WHISPER_TICKET_SECRET.Length -lt 32) {
        throw 'The audio host signing configuration is invalid.'
    }
    & '.\.venv\Scripts\python.exe' -m uvicorn server.app:app --host 127.0.0.1 --port $Port
    if ($LASTEXITCODE -ne 0) { throw "Summarization server exited with code $LASTEXITCODE" }
} finally {
    $env:WHISPER_TICKET_SECRET = $previousSecret
    Pop-Location
}
