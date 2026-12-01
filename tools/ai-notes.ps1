param(
    [ValidateSet('Start', 'StartBart', 'StartWhisper', 'Configure', 'ConfigureBart', 'ConfigureWhisper', 'Validate', 'Check', 'Run', 'Build')]
    [string]$Action = 'Run',
    [string]$PrimaryUrl,
    [string[]]$BackupUrl = @(),
    [string]$BartUrl,
    [string[]]$WhisperUrl = @(),
    [ValidateSet('debug', 'profile', 'release')]
    [string]$Mode = 'debug',
    [string]$Device,
    [string]$ModelDirectory
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoPath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$configPath = Join-Path $repoPath 'config/ai-notes.json'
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

if ($Action -in @('Start', 'StartBart', 'StartWhisper')) {
    $service = switch ($Action) {
        'Start' { 'Qwen' }
        'StartBart' { 'BART' }
        'StartWhisper' { 'Whisper' }
    }
    if ($service -eq 'Qwen') {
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
    }
    if ([string]::IsNullOrWhiteSpace($ModelDirectory)) {
        $desktop = [Environment]::GetFolderPath('DesktopDirectory')
        $libraryInstall = Join-Path $desktop 'JM Notes AI Library/JM Notes AI'
        $ModelDirectory = if (Test-Path -LiteralPath (Join-Path $libraryInstall 'start-windows.ps1') -PathType Leaf) {
            $libraryInstall
        } else {
            Join-Path $desktop 'JM Notes AI'
        }
    }
    $launcher = Join-Path $ModelDirectory 'start-windows.ps1'
    if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) {
        throw "Model launcher is missing at $launcher. Extract the Windows bundle or pass -ModelDirectory. See docs/ai-models.md"
    }
    Write-Output "Starting $service. Leave this terminal open while using the service"
    & $launcher -Service $service
    return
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

function Get-LocalAiAddress {
    $tailscale = Get-Command tailscale -ErrorAction SilentlyContinue
    if (-not $tailscale) { throw 'Install and connect Tailscale, or supply the private URL explicitly' }
    $status = & $tailscale.Source status --json | ConvertFrom-Json
    if ($status.BackendState -ne 'Running' -or -not $status.Self.DNSName) {
        throw 'Connect Tailscale or supply the private URL explicitly'
    }
    return 'https://' + $status.Self.DNSName.TrimEnd('.') + '/'
}

function ConvertTo-BartAddresses([string]$Value) {
    if (-not $Value.Trim()) { return '' }
    $hosts = @($Value.Split(',') | ForEach-Object { ConvertTo-AiAddress $_ } | Select-Object -Unique)
    if ($hosts.Count -gt 3) { throw 'Configure at most three BART hosts' }
    return ($hosts -join ',')
}

function Read-AiConfig([string]$Path) {
    if ((Get-Item -LiteralPath $Path).Length -gt 16384) { throw 'The AI endpoint configuration is too large' }
    $settings = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    if ($settings -isnot [pscustomobject]) { throw 'The AI endpoint configuration must be a JSON object' }
    $keys = @($settings.PSObject.Properties.Name)
    $qwen = $settings.PSObject.Properties['AI_NOTES_API_URLS']
    if (($keys | Where-Object { $_ -notin @('AI_NOTES_API_URLS', 'BART_API_URL', 'WHISPER_API_URLS') }) -or
        !$qwen -or $qwen.Value -isnot [string]) {
        throw 'Use AI_NOTES_API_URLS, BART_API_URL and WHISPER_API_URLS only. Keep credentials out of this file'
    }
    $values = @($qwen.Value.Split(',') | ForEach-Object { ConvertTo-AiAddress $_ } | Select-Object -Unique)
    if ($values.Count -lt 1 -or $values.Count -gt 3) { throw 'Configure between one and three Qwen hosts' }
    $bart = $settings.PSObject.Properties['BART_API_URL']
    $result = @{ AI_NOTES_API_URLS = ($values -join ',') }
    if ($bart) {
        if ($bart.Value -isnot [string]) { throw 'BART_API_URL must be a string' }
        $result.BART_API_URL = ConvertTo-BartAddresses $bart.Value
    }
    $whisper = $settings.PSObject.Properties['WHISPER_API_URLS']
    if ($whisper) {
        if ($whisper.Value -isnot [string]) { throw 'WHISPER_API_URLS must be a string' }
        if ($whisper.Value.Trim()) {
            $hosts = @($whisper.Value.Split(',') | ForEach-Object { ConvertTo-AiAddress $_ } | Select-Object -Unique)
            if ($hosts.Count -gt 3) { throw 'Configure at most three Whisper hosts' }
            $result.WHISPER_API_URLS = $hosts -join ','
        } else { $result.WHISPER_API_URLS = '' }
    }
    return $result
}

if ($Action -in @('Configure', 'ConfigureBart', 'ConfigureWhisper')) {
    $existing = @{}
    if (Test-Path -LiteralPath $configPath -PathType Leaf) {
        $existing = Read-AiConfig $configPath
    }
    if ($Action -in @('ConfigureBart', 'ConfigureWhisper')) {
        if ($Action -eq 'ConfigureBart' -and -not $BartUrl) { $BartUrl = Get-LocalAiAddress }
        if ($Action -eq 'ConfigureWhisper' -and -not $WhisperUrl) { $WhisperUrl = @(Get-LocalAiAddress) }
        if (-not $existing['AI_NOTES_API_URLS']) {
            $existing.AI_NOTES_API_URLS = ConvertTo-AiAddress (Get-LocalAiAddress)
        }
    } else {
        if (-not $PrimaryUrl) { $PrimaryUrl = Get-LocalAiAddress }
        $addresses = @(@($PrimaryUrl) + $BackupUrl | ForEach-Object { ConvertTo-AiAddress $_ } | Select-Object -Unique)
        if ($addresses.Count -gt 3) { throw 'Configure at most three Qwen hosts' }
        $existing.AI_NOTES_API_URLS = $addresses -join ','
    }
    if ($BartUrl) { $existing.BART_API_URL = ConvertTo-BartAddresses $BartUrl }
    if ($WhisperUrl) {
        $hosts = @($WhisperUrl | ForEach-Object { ConvertTo-AiAddress $_ } | Select-Object -Unique)
        if ($hosts.Count -gt 3) { throw 'Configure at most three Whisper hosts' }
        $existing.WHISPER_API_URLS = $hosts -join ','
    }
    $json = $existing | ConvertTo-Json
    [IO.File]::WriteAllText($configPath, $json, [Text.UTF8Encoding]::new($false))
    Write-Output "Saved model addresses in $configPath"
    return
}

if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    throw 'Run .\tools\ai-notes.ps1 -Action Configure before building or running the app'
}
$config = Read-AiConfig $configPath
$addresses = @($config.AI_NOTES_API_URLS.Split(','))

if ($Action -eq 'Validate') {
    Write-Output "Valid developer configuration: $($addresses.Count) Qwen host(s)"
    $bartRoute = $config['BART_API_URL']
    if (!$bartRoute) { $bartRoute = 'team audio route' }
    Write-Output "BART route: $bartRoute"
    $whisperRoute = $config['WHISPER_API_URLS']
    if (!$whisperRoute) { $whisperRoute = 'team audio route' }
    Write-Output "Whisper route: $whisperRoute"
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
    if ($config['BART_API_URL']) {
        foreach ($address in $config.BART_API_URL.Split(',')) {
            try {
                $health = Invoke-RestMethod -Uri ($address + 'bart/health') -TimeoutSec 8 -MaximumRedirection 0
                if ($health.service -ne 'jm-bart') { throw 'Unexpected BART service' }
                Write-Host "BART API is reachable at $address"
            } catch {
                Write-Host "BART is unavailable at $address"
            }
        }
    } else {
        Write-Host 'BART uses the team audio route. Check it from the signed-in app.'
    }
    if ($config['WHISPER_API_URLS']) {
        $available = $false
        foreach ($address in $config.WHISPER_API_URLS.Split(',')) {
            try {
                $health = Invoke-RestMethod -Uri ($address + 'whisper/health') -TimeoutSec 8 -MaximumRedirection 0
                if ($health.model_available -and $health.authentication_configured) {
                    $available = $true
                    Write-Host "Whisper is ready at $address"
                }
            } catch { Write-Host "Whisper is unavailable at $address" }
        }
        if (!$available) { throw 'No configured Whisper host is ready. Run StartWhisper and check its private route' }
    }
    if ($reachable -eq 0) {
        throw 'No configured private route reached Qwen. Start Qwen on one of its configured hosts'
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
