param(
    [ValidateSet('Start', 'Configure', 'Validate', 'Check', 'Run', 'Build')]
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
$localAddress = 'http://127.0.0.1:8765/'

function Test-AiHealth([string]$Address, [string]$Label, [int]$TimeoutSeconds = 8) {
    Add-Type -AssemblyName System.Net.Http
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    if ([Uri]::new($Address).IsLoopback) { $handler.UseProxy = $false }
    $client = [Net.Http.HttpClient]::new($handler)
    $client.Timeout = [TimeSpan]::FromSeconds($TimeoutSeconds)
    try {
        $response = $client.GetAsync($Address + 'v1/health').GetAwaiter().GetResult()
        try {
            $status = [int]$response.StatusCode
            if ($status -eq 401) {
                $body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
                try {
                    $code = ($body | ConvertFrom-Json).detail.code
                } catch {
                    $code = $null
                }
                if ($code -eq 'sign_in_required') {
                    Write-Host "$Label reached the J&M Notes sign-in check (HTTP 401)"
                    return $true
                }
            }
            Write-Host "$Label returned HTTP $status without the expected J&M Notes response"
        } finally {
            $response.Dispose()
        }
    } catch {
        Write-Host "$Label could not be reached. $($_.Exception.GetBaseException().Message)"
    } finally {
        $client.Dispose()
    }
    return $false
}

if ($Action -eq 'Start') {
    $localUri = [Uri]::new($localAddress)
    $listeners = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
    $portInUse = $listeners | Where-Object {
        $_.Port -eq $localUri.Port -and $_.Address.ToString() -in @($localUri.Host, '0.0.0.0', '::')
    } | Select-Object -First 1
    if ($portInUse) {
        if (Test-AiHealth $localAddress 'AI server on this PC' 3) {
            Write-Output 'The AI server is already running. You can use AI notes now'
            return
        }
        throw "Port $($localUri.Port) is occupied by a listener that did not respond as J&M Notes. Check the process using that port before starting the AI server"
    }
    $desktopPath = [Environment]::GetFolderPath('DesktopDirectory')
    $launcher = Join-Path $desktopPath 'FYP LLM Lab\api\Start_AI_Server.ps1'
    if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) {
        throw "AI server launcher is missing at $launcher"
    }
    Write-Output 'Starting the AI server. Leave this terminal open while using AI notes'
    Push-Location -LiteralPath $repoPath
    try { & $launcher; $serverExit = $LASTEXITCODE }
    finally { Pop-Location }
    exit $serverExit
}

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
    $tailscale = Get-Command tailscale -ErrorAction SilentlyContinue
    if ($tailscale) {
        try {
            $status = & $tailscale.Source status --json | ConvertFrom-Json
            Write-Host "Tailscale on this PC: $($status.BackendState)"
            if ($status.BackendState -ne 'Running') {
                Write-Host 'Connect this PC in Tailscale before checking the private URLs'
            }
        } catch {
            Write-Host 'Could not read Tailscale status. Check the Tailscale app on this PC'
        }
    } else {
        Write-Host 'Tailscale is not available on this PC'
    }
    if (-not (Test-AiHealth $localAddress 'AI server on this PC')) {
        Write-Host 'If this PC hosts the model, run .\tools\ai-notes.ps1 -Action Start in another terminal'
    }
    $reachable = 0
    foreach ($address in $addresses) {
        if (Test-AiHealth $address "Private route $address") { $reachable++ }
    }
    if ($reachable -eq 0) {
        throw 'No configured private route reached the AI server. On the model host, check tailscale serve status'
    }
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
