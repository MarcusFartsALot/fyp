param([int]$Port = 8001)
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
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
                Write-Host "BART is already running on port $Port. Open Ask AI in your notebook."
                return
            }
            throw "Port $Port is in use by another service. Free the port before starting BART."
        }
    } finally { $client.Dispose() }
    $env:BART_PORT = "$Port"
    if (-not $env:WHISPER_TICKET_SECRET) {
        $config = Select-String -LiteralPath '../whisper/.env' -Pattern '^WHISPER_TICKET_SECRET=([A-Za-z0-9_-]{32,})$'
        if (-not $config) { throw 'Set WHISPER_TICKET_SECRET for the BART server.' }
        $env:WHISPER_TICKET_SECRET = $config.Matches[0].Groups[1].Value
    }
    & '.\.venv\Scripts\python.exe' -m uvicorn server.app:app --host 127.0.0.1 --port $Port
    if ($LASTEXITCODE -ne 0) { throw "Summarization server exited with code $LASTEXITCODE" }
} finally { Pop-Location }
