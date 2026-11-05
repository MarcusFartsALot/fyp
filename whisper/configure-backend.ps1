param(
    [Parameter(Mandatory = $true)][string]$ServerUrl,
    [ValidatePattern('^[a-z]{20}$')][string]$ProjectRef = 'ewvocnlcakdsupaiafok'
)
$ErrorActionPreference = 'Stop'
$endpoint = [Uri]$ServerUrl
if ($endpoint.Scheme -ne 'wss' -or -not $endpoint.Host -or
    $endpoint.AbsolutePath -ne '/ws/transcribe' -or $endpoint.UserInfo -or
    $endpoint.Query -or $endpoint.Fragment) {
    throw 'Use the stable wss://COMPUTER.HOSTNAME/ws/transcribe address.'
}
$configPath = Join-Path $PSScriptRoot '.env'
$configuration = [IO.File]::ReadAllText($configPath)
$secretMatch = [regex]::Match($configuration, '(?m)^WHISPER_TICKET_SECRET=([A-Za-z0-9_-]{32,})\s*$')
if (-not $secretMatch.Success) {
    throw 'Set WHISPER_TICKET_SECRET to at least 32 random URL-safe characters in whisper/.env first.'
}
$secretsFile = Join-Path ([IO.Path]::GetTempPath()) ('jm-whisper-' + [guid]::NewGuid().ToString('N') + '.env')
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    [IO.File]::WriteAllText($secretsFile, "WHISPER_WS_URL=$ServerUrl`nWHISPER_TICKET_SECRET=$($secretMatch.Groups[1].Value)`n")
    & npx.cmd --yes supabase secrets set --env-file $secretsFile --project-ref $ProjectRef --yes
    if ($LASTEXITCODE -ne 0) { throw 'Backend configuration failed. Run npx supabase login first.' }
    & npx.cmd --yes supabase functions deploy transcription-session --project-ref $ProjectRef --yes
    if ($LASTEXITCODE -ne 0) { throw 'Could not deploy transcription-session.' }
    Write-Host 'Backend connection configured. Users can press Record without entering an address.'
} finally {
    if (Test-Path -LiteralPath $secretsFile) { Remove-Item -LiteralPath $secretsFile -Force }
    Pop-Location
}
