param(
    [ValidateSet('Configure', 'Validate', 'Check', 'Run', 'Build')]
    [string]$Action = 'Run',
    [string]$PrimaryUrl,
    [string[]]$BackupUrl = @(),
    [ValidateSet('debug', 'profile', 'release')]
    [string]$Mode = 'debug',
    [string]$Device
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoPath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$localPath = Join-Path $repoPath '.local'
$configPath = Join-Path $localPath 'ai-notes.json'

function ConvertTo-AiAddress([string]$Value) {
    $address = $null
    if (-not [Uri]::TryCreate($Value.Trim(), [UriKind]::Absolute, [ref]$address) -or
        $address.Scheme -ne 'https' -or -not $address.Host.EndsWith('.ts.net') -or
        $address.UserInfo -or $address.Query -or $address.Fragment -or
        $address.AbsolutePath -ne '/' -or $address.Port -ne 443) {
        throw 'Use a private Tailscale HTTPS address, without credentials or a path'
    }
    return $address.AbsoluteUri
}

if ($Action -eq 'Configure') {
    if (-not $PrimaryUrl) {
        $tailscale = Get-Command tailscale -ErrorAction SilentlyContinue
        if (-not $tailscale) { throw 'Supply -PrimaryUrl or install and connect Tailscale first' }
        $status = & $tailscale.Source status --json | ConvertFrom-Json
        if ($status.BackendState -ne 'Running' -or -not $status.Self.DNSName) {
            throw 'Connect Tailscale or supply -PrimaryUrl'
        }
        $PrimaryUrl = 'https://' + $status.Self.DNSName.TrimEnd('.') + '/'
    }
    $addresses = @(@($PrimaryUrl) + $BackupUrl | ForEach-Object { ConvertTo-AiAddress $_ } | Select-Object -Unique)
    if ($addresses.Count -gt 3) { throw 'Configure at most three model hosts' }
    [void][IO.Directory]::CreateDirectory($localPath)
    $json = @{ AI_NOTES_API_URLS = ($addresses -join ',') } | ConvertTo-Json
    [IO.File]::WriteAllText($configPath, $json, [Text.UTF8Encoding]::new($false))
    Write-Output "Saved $($addresses.Count) model host(s) in $configPath"
    return
}

if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    throw 'Run .\tools\ai-notes.ps1 -Action Configure before building or running the app'
}
if ((Get-Item -LiteralPath $configPath).Length -gt 16384) { throw 'The AI endpoint configuration is too large' }
$config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
$keys = @($config.PSObject.Properties.Name)
if ($keys.Count -ne 1 -or $keys[0] -ne 'AI_NOTES_API_URLS' -or $config.AI_NOTES_API_URLS -isnot [string]) {
    throw 'The local file must contain only AI_NOTES_API_URLS, never passwords or access tokens'
}
$addresses = @($config.AI_NOTES_API_URLS.Split(',') | ForEach-Object { ConvertTo-AiAddress $_ } | Select-Object -Unique)
if ($addresses.Count -lt 1 -or $addresses.Count -gt 3) { throw 'Configure between one and three model hosts' }

if ($Action -eq 'Validate') {
    Write-Output "Valid developer configuration: $($addresses.Count) model host(s)"
    return
}
if ($Action -eq 'Check') {
    $reachable = 0
    foreach ($address in $addresses) {
        try {
            $response = Invoke-WebRequest -Uri ($address + 'v1/health') -UseBasicParsing -TimeoutSec 8
            Write-Output "$address returned HTTP $($response.StatusCode) without sign-in - check server authentication"
        } catch {
            $httpResponse = $_.Exception.Response
            if ($null -ne $httpResponse -and [int]$httpResponse.StatusCode -eq 401) {
                $reachable++
                Write-Output "$address HTTPS reachable; sign-in required as expected"
            } else {
                Write-Output "$address not reachable - check the host server and Tailscale"
            }
        }
    }
    if ($reachable -eq 0) { throw 'No protected AI endpoint is reachable' }
    return
}

$flutter = Get-Command flutter -ErrorAction Stop
$flutterArguments = @()
if ($Action -eq 'Build') { $flutterArguments = @('build', 'apk', "--$Mode") }
else {
    $flutterArguments = @('run', "--$Mode")
    if ($Device) { $flutterArguments += @('-d', $Device) }
}
$flutterArguments += "--dart-define-from-file=$configPath"
Push-Location -LiteralPath $repoPath
try { & $flutter.Source @flutterArguments; $buildExit = $LASTEXITCODE }
finally { Pop-Location }
exit $buildExit
