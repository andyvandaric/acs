# install.ps1 - Install ACS for Windows
# Usage: $env:ACS_DOWNLOAD_CODE="<CODE>"; irm https://dl.uikode.com/install.ps1 | iex
# Or:    pwsh -NoProfile -ExecutionPolicy Bypass -File install.ps1 -Code <CODE>

param(
    [Alias("v")]
    [string]$Version = $env:ACS_VERSION,
    [Alias("c", "code")]
    [string]$DownloadCode = $env:ACS_DOWNLOAD_CODE,
    [Alias("k", "key")]
    [string]$LicenseKey = $env:ACS_LICENSE_KEY,
    [string]$Pack = $env:ACS_PACK,
    [string]$Modules = $env:ACS_MODULES,
    [Alias("l", "list")]
    [switch]$ListVersions,
    [Alias("h")]
    [switch]$Help
)

if ($args -and $args.Count -gt 0) {
    for ($i = 0; $i -lt $args.Count; $i++) {
        $arg = [string]$args[$i]
        if ($arg -eq "--pack") {
            if ($i + 1 -ge $args.Count -or [string]::IsNullOrWhiteSpace([string]$args[$i + 1])) {
                throw "--pack requires a value"
            }
            $i++
            $Pack = [string]$args[$i]
        } elseif ($arg -like "--pack=*") {
            $Pack = $arg.Substring(7)
        } elseif ($arg -eq "--modules") {
            if ($i + 1 -ge $args.Count -or [string]::IsNullOrWhiteSpace([string]$args[$i + 1])) {
                throw "--modules requires a value"
            }
            $i++
            $Modules = [string]$args[$i]
        } elseif ($arg -like "--modules=*") {
            $Modules = $arg.Substring(10)
        }
    }
}

function ConvertTo-NormalizedModulesCsv {
    param([object]$Value)
    if ($null -eq $Value) { return "" }
    if ($Value -is [string]) {
        $items = $Value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
        return ($items -join ',')
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        $items = @()
        foreach ($entry in $Value) {
            if ($null -ne $entry) {
                $s = ([string]$entry).Trim()
                if ($s -ne "") { $items += $s }
            }
        }
        return ($items -join ',')
    }
    return ([string]$Value).Trim()
}

function Assert-SafePackValue {
    param(
        [string]$Value,
        [string]$FieldName,
        [switch]$AllowComma
    )
    if ([string]::IsNullOrWhiteSpace($Value)) { return "" }
    $trimmed = $Value.Trim()
    $pattern = if ($AllowComma) { '^[a-zA-Z0-9_,-]+$' } else { '^[a-zA-Z0-9_-]+$' }
    if ($trimmed -notmatch $pattern) {
        throw "Invalid characters in $FieldName (allowed: $pattern)"
    }
    return $trimmed
}

function Resolve-TicketPackConfig {
    param(
        [object]$TicketData,
        [string]$ExplicitPack,
        [string]$ExplicitModules
    )
    $safeExplicitPack = Assert-SafePackValue -Value $ExplicitPack -FieldName "pack"
    $normExplicitMods = ConvertTo-NormalizedModulesCsv -Value $ExplicitModules
    $safeExplicitMods = Assert-SafePackValue -Value $normExplicitMods -FieldName "modules" -AllowComma

    $rawTicketPack = if ($TicketData -and $TicketData.PSObject.Properties['pack']) { [string]$TicketData.pack } else { "" }
    $safeTicketPack = Assert-SafePackValue -Value $rawTicketPack -FieldName "ticket pack"

    $rawTicketMods = if ($TicketData -and $TicketData.PSObject.Properties['modules']) { $TicketData.modules } else { $null }
    $normTicketMods = ConvertTo-NormalizedModulesCsv -Value $rawTicketMods
    $safeTicketMods = Assert-SafePackValue -Value $normTicketMods -FieldName "ticket modules" -AllowComma

    $resolvedPack = if ($safeExplicitPack) { $safeExplicitPack } elseif ($safeTicketPack) { $safeTicketPack } else { "full" }
    $resolvedModules = if ($safeExplicitMods) {
        $safeExplicitMods
    } elseif ((-not $safeExplicitPack -or $safeExplicitPack -eq $safeTicketPack) -and $safeTicketMods) {
        $safeTicketMods
    } else {
        ""
    }

    return [PSCustomObject]@{
        Pack    = $resolvedPack
        Modules = $resolvedModules
    }
}

$Pack = Assert-SafePackValue -Value $Pack -FieldName "pack"
$Modules = Assert-SafePackValue -Value (ConvertTo-NormalizedModulesCsv -Value $Modules) -FieldName "modules" -AllowComma

# Enable TLS 1.2 for older Windows 10 / PowerShell 5.1 environments
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {}

if ($env:ACS_LIST -eq "1" -or $env:ACS_LIST -eq "true") {
    $ListVersions = $true
}

if ($Help) {
    Write-Host ""
    Write-Host "ACS - Universal Installer" -ForegroundColor Cyan
    Write-Host "------------------------------------"
    Write-Host "Usage:"
    Write-Host "  .\install.ps1 -Code <CODE> [options]"
    Write-Host "  `$env:ACS_DOWNLOAD_CODE='<CODE>'; irm https://dl.uikode.com/install.ps1 | iex"
    Write-Host ""
    Write-Host "Options:"
    Write-Host "  -Code, -c <code-8-chars>   8-character ACS download code from https://uikode.com/member"
    Write-Host "  -Version, -v <version>     Install or rollback to specific version (e.g. v1.4.0 or 1.4.0)"
    Write-Host "  -LicenseKey, -k <key>      ACS license key (or set `$env:ACS_LICENSE_KEY)"
    Write-Host "  -Pack, --pack <pack>       Install pack preset: full, medium, lite, custom (or `$env:ACS_PACK)"
    Write-Host "  -Modules, --modules <csv>  Comma-separated module IDs (or `$env:ACS_MODULES)"
    Write-Host "  -ListVersions, -l          List all available releases on CDN"
    Write-Host "  -Help, -h                  Show this help screen"
    Write-Host ""
    Write-Host "Environment Variables:"
    Write-Host "  `$env:ACS_DOWNLOAD_CODE = 'CODE'   8-character single-use code from Member Area"
    Write-Host "  `$env:ACS_VERSION = 'v1.4.0'       Pinned version for piped iex execution"
    Write-Host "  `$env:ACS_LICENSE_KEY = 'KEY'      ACS license key for automated activation"
    Write-Host "  `$env:ACS_PACK = 'lite'            Install pack preset (full, medium, lite, custom)"
    Write-Host "  `$env:ACS_MODULES = 'a,b'          Comma-separated module IDs"
    Write-Host "  `$env:ACS_LIST = '1'               List available versions"
    Write-Host ""
    return
}

if ($ListVersions) {
    Write-Host ""
    Write-Host "ACS - Available Releases" -ForegroundColor Cyan
    Write-Host ("-" * 36)
    Write-Host ""
    $vData = $null
    try {
        $vData = Invoke-RestMethod -Uri "https://dl.uikode.com/acs/versions.json" -UseBasicParsing -TimeoutSec 10
    } catch {
        try {
            $vData = Invoke-RestMethod -Uri "https://dl.uikode.com/versions.json" -UseBasicParsing -TimeoutSec 10
        } catch {}
    }

    if ($vData -and $vData.versions) {
        Write-Host "  Latest Version: $($vData.latest)" -ForegroundColor Green
        Write-Host ""
        Write-Host "  Available Releases:"
        foreach ($v in $vData.versions) {
            $marker = if ($v -eq $vData.latest) { " (latest)" } else { "" }
            Write-Host "    - $v$marker"
        }
    } else {
        Write-Host "  Latest Version: v1.6.0" -ForegroundColor Green
        Write-Host "  Available Releases: v1.6.0, v1.4.0"
    }
    Write-Host ""
    Write-Host "  To install or rollback to a specific version:" -ForegroundColor Cyan
    Write-Host "    `$env:ACS_VERSION = 'v1.4.0'; irm https://dl.uikode.com/install.ps1 | iex" -ForegroundColor White
    Write-Host "    pwsh -File install.ps1 -Version v1.4.0" -ForegroundColor White
    Write-Host ("-" * 36)
    Write-Host ""
    return
}

# --- PS5 Bootstrap: detect PS version and relaunch in PS7 if needed -----------
# This section MUST be parseable by PowerShell 5.1 (no PS7 syntax)
if ($PSVersionTable.PSVersion.Major -lt 7) {
    Write-Host ""
    Write-Host "ACS - Agnostic Config Suites" -ForegroundColor Cyan
    Write-Host "------------------------------------"
    Write-Host ""
    Write-Host "  !! PowerShell $($PSVersionTable.PSVersion) detected - PS 7+ required." -ForegroundColor Yellow

    # Check if pwsh already exists
    $pwshPath = $null
    $pwshCmd = Get-Command pwsh -ErrorAction SilentlyContinue
    if ($pwshCmd) {
        $pwshPath = $pwshCmd.Source
    } elseif (Test-Path -LiteralPath (Join-Path $env:ProgramFiles "PowerShell\7\pwsh.exe")) {
        $pwshPath = Join-Path $env:ProgramFiles "PowerShell\7\pwsh.exe"
    } elseif (Test-Path -LiteralPath (Join-Path ${env:ProgramFiles(x86)} "PowerShell\7\pwsh.exe")) {
        $pwshPath = Join-Path ${env:ProgramFiles(x86)} "PowerShell\7\pwsh.exe"
    }

    # Relaunch in pwsh if available
    if ($pwshPath) {
        Write-Host "  OK PowerShell 7 found at: $pwshPath" -ForegroundColor Green
        Write-Host "  Re-launching installer in pwsh..." -ForegroundColor Cyan

        # Reuse existing script file if running locally, or download to temp if piped
        $isLocalFile = ($PSCommandPath -and (Test-Path -LiteralPath $PSCommandPath))
        $tempScript = if ($isLocalFile) { $PSCommandPath } else { Join-Path $env:TEMP "acs-install-relaunch.ps1" }
        try {
            if (-not $isLocalFile) {
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                try {
                    Invoke-WebRequest -Uri "https://dl.uikode.com/acs/install.ps1" -OutFile $tempScript -UseBasicParsing -TimeoutSec 30
                } catch {
                    try {
                        Invoke-WebRequest -Uri "https://dl.uikode.com/install.ps1" -OutFile $tempScript -UseBasicParsing -TimeoutSec 30
                    } catch {
                        Invoke-WebRequest -Uri "https://raw.githubusercontent.com/andyvandaric/acs/main/install.ps1" -OutFile $tempScript -UseBasicParsing -TimeoutSec 30
                    }
                }
            }
            $childArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $tempScript)
            if ($Version) { $childArgs += @("-Version", $Version) }
            if ($DownloadCode) { $childArgs += @("-Code", $DownloadCode) }
            if ($LicenseKey) { $childArgs += @("-LicenseKey", $LicenseKey) }
            if ($Pack) { $childArgs += @("-Pack", $Pack) }
            if ($Modules) { $childArgs += @("-Modules", $Modules) }
            & "$pwshPath" @childArgs
            $childExit = $LASTEXITCODE
            if ($childExit -ne 0) {
                if ($PSCommandPath) {
                    exit $childExit
                }
                return
            }
        } catch {
            # Fallback: pipe method if script file launch fails completely
            Write-Host "  Retrying with pipe method..." -ForegroundColor Yellow
            $pipeEnv = ""
            if ($DownloadCode) { $pipeEnv += "`$env:ACS_DOWNLOAD_CODE='$DownloadCode'; " }
            if ($LicenseKey) { $pipeEnv += "`$env:ACS_LICENSE_KEY='$LicenseKey'; " }
            if ($Pack) { $pipeEnv += "`$env:ACS_PACK='$Pack'; " }
            if ($Modules) { $pipeEnv += "`$env:ACS_MODULES='$Modules'; " }
            & $pwshPath -NoProfile -ExecutionPolicy Bypass -Command "$pipeEnv try { irm https://dl.uikode.com/install.ps1 | iex } catch { irm https://raw.githubusercontent.com/andyvandaric/acs/main/install.ps1 | iex }"
            if ($LASTEXITCODE -ne 0) {
                if ($PSCommandPath) {
                    exit $LASTEXITCODE
                }
                return
            }
        } finally {
            if (-not $isLocalFile) {
                Remove-Item -LiteralPath "$tempScript" -Force -ErrorAction SilentlyContinue
            }
        }

        # Propagate PATH after pwsh finishes
        $acsDir = if ($env:ACS_INSTALL_DIR) { $env:ACS_INSTALL_DIR } else { Join-Path ([Environment]::GetFolderPath("UserProfile")) ".acs\bin" }
        if (((Test-Path -LiteralPath (Join-Path $acsDir "acs.exe")) -or (Test-Path -LiteralPath (Join-Path $acsDir "acs-cli.exe"))) -and ($env:Path -notlike "*$acsDir*")) {
            $env:Path = "$acsDir;$env:Path"
        }
        return
    }

    Write-Host "  PowerShell 7 not found. Continuing directly with Windows PowerShell..." -ForegroundColor Cyan
}

# --- Install-ACS: Compatible with PowerShell 5.1 and 7+ -----------------------

function Install-ACS {
param(
    [string]$TargetVersion,
    [string]$LicenseKey,
    [string]$DownloadCode,
    [string]$Pack,
    [string]$Modules
)
$ErrorActionPreference = "Stop"

if ($TargetVersion) {
    $tag = if ($TargetVersion.StartsWith("v")) { $TargetVersion } else { "v$TargetVersion" }
    $PRIMARY_CDN_BASE = "https://dl.uikode.com/acs/$tag"
    $FALLBACK_CDN_BASE = "https://github.com/andyvandaric/acs/releases/download/$tag"
} else {
    $PRIMARY_CDN_BASE = "https://dl.uikode.com/acs"
    $FALLBACK_CDN_BASE = "https://github.com/andyvandaric/acs/releases/latest/download"
}
$INSTALL_DIR = if ($env:ACS_INSTALL_DIR) { $env:ACS_INSTALL_DIR } else { Join-Path ([Environment]::GetFolderPath("UserProfile")) ".acs\bin" }

$isPS7 = ($PSVersionTable.PSVersion.Major -ge 7)
$markOk = if ($isPS7) { "`u{2705} " } else { "[OK] " }
$markWarn = if ($isPS7) { "`u{26A0}`u{FE0F}  " } else { "[WARN] " }
$markErr = if ($isPS7) { "`u{274C} " } else { "[ERR] " }
$markBolt = if ($isPS7) { "`u{26A1} " } else { ">> " }

function Info($msg) { Write-Host "  $msg" }
function Ok($msg) { Write-Host "$script:markOk$msg" -ForegroundColor Green }
function Warn($msg) { Write-Host "$script:markWarn$msg" -ForegroundColor Yellow }
function Err($msg) { Write-Host "$script:markErr$msg" -ForegroundColor Red; throw $msg }

Write-Host ""
Write-Host "$markBolt ACS - Agnostic Config Suites" -ForegroundColor Cyan
Write-Host ("-" * 36)
Write-Host ""

# --- Download Code & License Key Validation (Zero-Leak Gate) -----------------
if (-not $DownloadCode -and -not $LicenseKey) {
    if ([Environment]::UserInteractive -and -not [Console]::IsInputRedirected) {
        Write-Host ">> Masukkan 8-karakter Download Code Anda dari https://uikode.com/member" -ForegroundColor Cyan
        $entered = Read-Host "Download Code"
        if ($entered) {
            $DownloadCode = $entered.Trim().ToUpper()
        }
    }
}

if (-not $DownloadCode -and -not $LicenseKey) {
    Write-Host ""
    Write-Host "$script:markErr Download Code diperlukan untuk mengunduh biner resmi ACS Core." -ForegroundColor Red
    Write-Host ""
    Write-Host "Panduan Pengambilan Kode:" -ForegroundColor Yellow
    Write-Host "1. Login ke Member Area: https://uikode.com/member"
    Write-Host "2. Pada lisensi aktif Anda, klik 'Generate Download Code' (kode 8-karakter, berlaku 15 menit)."
    Write-Host "3. Jalankan kembali script instalasi berikut di PowerShell:"
    Write-Host '   $env:ACS_DOWNLOAD_CODE="<KODE_8_KARAKTER>"; irm https://dl.uikode.com/install.ps1 | iex' -ForegroundColor Cyan
    Write-Host ""
    throw "Instalasi dibatalkan: Download Code tidak ditemukan."
}

if ($TargetVersion) {
    Info "Target Version: $tag (Pinned)"
}

# --- Detect Arch -------------------------------------------------------------
$arch = if ([Environment]::Is64BitOperatingSystem) {
    if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64" -or (Get-CimInstance Win32_Processor).Architecture -eq 12) {
        "arm64"
    } else {
        "amd64"
    }
} else {
    Err "32-bit Windows is not supported"
}

$PLATFORM = "windows-$arch"
$FILE_NAME = "acs-$PLATFORM.exe"
Info "Platform: $PLATFORM"

# --- Fetch manifest for SHA-256 integrity (Dual-Track) -----------------------
Write-Host ""
Info "Fetching release manifest..."

$MANIFEST_URL = "$PRIMARY_CDN_BASE/manifest.json"
$FALLBACK_MANIFEST_URL = "$FALLBACK_CDN_BASE/manifest.json"
$EXPECTED_SHA = $null
$VERSION = $null
$manifest = $null

try {
    $manifest = Invoke-RestMethod -Uri $MANIFEST_URL -UseBasicParsing -TimeoutSec 15
} catch {
    Warn "Primary CDN manifest fetch failed: $($_.Exception.Message)"
    Info "Attempting fallback to GitHub Releases manifest..."
    try {
        $manifest = Invoke-RestMethod -Uri $FALLBACK_MANIFEST_URL -UseBasicParsing -TimeoutSec 15
    } catch {
        Warn "Fallback manifest also unavailable ($($_.Exception.Message)). Proceeding..."
    }
}

if ($manifest) {
    if ($manifest.version) {
        $VERSION = $manifest.version
        Ok "Latest version: v$VERSION"
    }
    # Support both manifest formats and naming conventions (acs- vs acs-cli-):
    $candidates = @($FILE_NAME, "acs-cli-$PLATFORM.exe", "acs-$PLATFORM", "acs-cli-$PLATFORM")
    if ($manifest.files) {
        foreach ($c in $candidates) {
            if ($manifest.files.PSObject.Properties[$c]) {
                $EXPECTED_SHA = $manifest.files.$c
                $FILE_NAME = $c
                break
            }
        }
    } elseif ($manifest.artifacts) {
        if ($manifest.artifacts.PSObject.Properties[$PLATFORM]) {
            $EXPECTED_SHA = $manifest.artifacts.$PLATFORM.sha256
            if ($manifest.artifacts.$PLATFORM.file) {
                $FILE_NAME = $manifest.artifacts.$PLATFORM.file
            }
        } else {
            foreach ($c in $candidates) {
                $matched = $manifest.artifacts | Where-Object { $_.file -eq $c }
                if ($matched) {
                    $EXPECTED_SHA = $matched.sha256
                    $FILE_NAME = $matched.file
                    break
                }
            }
        }
    }
}

Info "Artifact: $FILE_NAME"

# WHY: Zero-OOM 80 KB chunked streaming to unverified .part file before SHA-256
# verification; staging kanonis di LOCALAPPDATA (SSOT: repos/installer/install.ps1).
function Get-StagingDir {
    $base = $env:LOCALAPPDATA
    if (-not $base) { $base = $env:TEMP }
    $dir = Join-Path $base "ACS\staging\acs-install-$(Get-Random)"
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    return $dir
}

function Invoke-StreamDownloadToFile {
    param([string]$Url, [string]$OutPath)
    # 1. On PowerShell 7+, use HttpClient streaming directly to FileStream
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        try {
            $client = [System.Net.Http.HttpClient]::new()
            $client.Timeout = [TimeSpan]::FromMinutes(10)
            try {
                $resp = $client.GetAsync($Url, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
                try {
                    [void]$resp.EnsureSuccessStatusCode()
                    $total = $resp.Content.Headers.ContentLength
                    $totalMb = if ($total -and $total -gt 0) { [math]::Round($total / 1MB, 1) } else { 0 }
                    $stream = $resp.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
                    $fs = [System.IO.File]::Create($OutPath)
                    $sw = [System.Diagnostics.Stopwatch]::StartNew()
                    try {
                        $buf = New-Object byte[] 81920
                        $read = 0
                        $lastMb = -1
                        $lastLogMb = 0
                        while (($n = $stream.Read($buf, 0, $buf.Length)) -gt 0) {
                            $fs.Write($buf, 0, $n)
                            $read += $n
                            $mb = [math]::Floor($read / 1MB)
                            if ($total -and $total -gt 0 -and $mb -ne $lastMb) {
                                $lastMb = $mb
                                $elapsed = [math]::Max(0.01, $sw.Elapsed.TotalSeconds)
                                $speedMb = [math]::Round(($read / 1MB) / $elapsed, 2)
                                Write-Progress -Activity "Downloading ACS Binary" -Status "$mb MB / $totalMb MB ($speedMb MB/s)" -PercentComplete ([math]::Min(100, ($read * 100 / $total)))
                            }
                            if ($mb -ge ($lastLogMb + 10)) {
                                $lastLogMb = $mb
                                if ($totalMb -gt 0) {
                                    Info "  Progress: $mb MB / $totalMb MB"
                                } else {
                                    Info "  Progress: $mb MB"
                                }
                            }
                        }
                        Write-Progress -Activity "Downloading ACS Binary" -Completed
                        return
                    } finally {
                        $fs.Dispose()
                        $stream.Dispose()
                    }
                } finally {
                    $resp.Dispose()
                }
            } finally {
                $client.Dispose()
            }
        } catch {
            Remove-Item $OutPath -Force -ErrorAction SilentlyContinue
            Warn "Stream interrupted ($($_.Exception.Message)); retrying via fallback client..."
        }
    }

    # 2. PowerShell 5.1 fallback: HttpWebRequest chunked streaming directly to FileStream
    $req = [System.Net.HttpWebRequest]::Create($Url)
    $req.Timeout = 600000
    $resp = $null
    $stream = $null
    $fs = $null
    try {
        $resp = $req.GetResponse()
        $total = $resp.ContentLength
        $totalMb = if ($total -and $total -gt 0) { [math]::Round($total / 1MB, 1) } else { 0 }
        $stream = $resp.GetResponseStream()
        $fs = [System.IO.File]::Create($OutPath)
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $buf = New-Object byte[] 81920
        $read = 0
        $lastMb = -1
        $lastLogMb = 0
        while (($n = $stream.Read($buf, 0, $buf.Length)) -gt 0) {
            $fs.Write($buf, 0, $n)
            $read += $n
            $mb = [math]::Floor($read / 1MB)
            if ($total -and $total -gt 0 -and $mb -ne $lastMb) {
                $lastMb = $mb
                $elapsed = [math]::Max(0.01, $sw.Elapsed.TotalSeconds)
                $speedMb = [math]::Round(($read / 1MB) / $elapsed, 2)
                Write-Progress -Activity "Downloading ACS Binary" -Status "$mb MB / $totalMb MB ($speedMb MB/s)" -PercentComplete ([math]::Min(100, ($read * 100 / $total)))
            }
            if ($mb -ge ($lastLogMb + 10)) {
                $lastLogMb = $mb
                if ($totalMb -gt 0) {
                    Info "  Progress: $mb MB / $totalMb MB"
                } else {
                    Info "  Progress: $mb MB"
                }
            }
        }
        Write-Progress -Activity "Downloading ACS Binary" -Completed
    } catch {
        if ($fs) { $fs.Dispose(); $fs = $null }
        Remove-Item $OutPath -Force -ErrorAction SilentlyContinue
        throw
    } finally {
        if ($fs) { $fs.Dispose() }
        if ($stream) { $stream.Dispose() }
        if ($resp) { $resp.Close() }
    }
}

function Test-Sha256File {
    param([string]$Path, [string]$Expected)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs = [System.IO.File]::OpenRead($Path)
    try {
        $hash = $sha.ComputeHash($fs)
        $actual = ([BitConverter]::ToString($hash) -replace '-','').ToLower()
        return $actual -eq $Expected.ToLower()
    } finally {
        $fs.Dispose()
        $sha.Dispose()
    }
}

# --- Download binary (Authorized Ticket Stream) -----------------------------
# WHY: Zero-leak gate — direct static downloads are prohibited. Binary is streamed
# only to clients holding a valid single-use ticket bound to their terminal IP.
Write-Host ""
$TMP_DIR = Get-StagingDir
$TMP_PART = Join-Path $TMP_DIR "$FILE_NAME.part"
$TMP_FILE = Join-Path $TMP_DIR $FILE_NAME

$API_BASE = if ($env:ACS_API_URL) { $env:ACS_API_URL.TrimEnd('/') } else { "https://api.uikode.com" }
Info "Requesting authorized download ticket from $API_BASE..."

$ticketPayload = @{
    platform = $PLATFORM
    product = "acs-core"
}
if ($DownloadCode) {
    $ticketPayload["code"] = $DownloadCode.Trim().ToUpper()
} elseif ($LicenseKey) {
    $ticketPayload["license_key"] = $LicenseKey.Trim()
    if ($Pack) {
        $ticketPayload["pack"] = $Pack
    }
    if ($Modules) {
        $ticketPayload["modules"] = @($Modules -split ',' | Where-Object { $_ -ne "" })
    }
}

$ticketJson = $ticketPayload | ConvertTo-Json -Compress
$ticketResp = $null
try {
    $ticketResp = Invoke-RestMethod -Uri "$API_BASE/api/v1/download/ticket" -Method Post -Body $ticketJson -ContentType "application/json" -TimeoutSec 45
} catch {
    $errMsg = $_.Exception.Message
    try {
        if ($_.ErrorDetails -and $_.ErrorDetails.Message) {
            $errJson = $_.ErrorDetails.Message | ConvertFrom-Json
            if ($errJson.error) { $errMsg = $errJson.error }
        }
    } catch {}
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "Gagal mendapatkan izin unduh dari server tiket: $errMsg`n`nPastikan Download Code Anda valid (didapatkan di https://uikode.com/member) dan lisensi berstatus aktif."
}

if (-not $ticketResp -or -not $ticketResp.success -or -not $ticketResp.data -or -not $ticketResp.data.download_url) {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "Respon server tiket tidak valid atau tidak memuat URL unduhan."
}

$packConfig = Resolve-TicketPackConfig -TicketData $ticketResp.data -ExplicitPack $Pack -ExplicitModules $Modules
$resolvedPack = $packConfig.Pack
$resolvedModules = $packConfig.Modules

$downloadPath = $ticketResp.data.download_url
$DOWNLOAD_STREAM_URL = if ($downloadPath.StartsWith("http")) { $downloadPath } else { "$API_BASE$downloadPath" }
Ok "Download ticket verified (expires in $($ticketResp.data.expires_in_seconds)s)"

Write-Host ""
Info "Downloading $FILE_NAME via authorized secure stream..."

try {
    Invoke-StreamDownloadToFile -Url $DOWNLOAD_STREAM_URL -OutPath $TMP_PART
} catch {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "Unduhan stream biner gagal: $($_.Exception.Message)"
}

$partSize = if (Test-Path -LiteralPath "$TMP_PART") { (Get-Item -LiteralPath "$TMP_PART").Length } else { 0 }
if ($partSize -lt 1000000) {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "Unduhan biner gagal: ukuran file terlalu kecil atau kosong ($partSize bytes)."
}

# Verify SHA-256 before atomic promotion to $TMP_FILE ----------------------
if ($EXPECTED_SHA) {
    Info "Verifying SHA-256 integrity..."
    if (-not (Test-Sha256File -Path $TMP_PART -Expected $EXPECTED_SHA)) {
        Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
        Err "SHA-256 mismatch! File rusak atau tidak valid. Expected: $EXPECTED_SHA. Aborted before install."
    }
    Ok "SHA-256 verified"
} else {
    Warn "Manifest SHA unavailable; size-guard only."
}

Move-Item -LiteralPath "$TMP_PART" -Destination "$TMP_FILE" -Force

$dlSize = (Get-Item -LiteralPath "$TMP_FILE").Length
if ($dlSize -lt 1000000) {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "Download failed: file too small ($dlSize bytes)."
}
$dlMB = [math]::Round($dlSize / 1MB, 1)
Ok "Download complete ($dlMB MB)"

# --- Install -----------------------------------------------------------------
Write-Host ""
Info "Installing to $INSTALL_DIR..."

# Stop running acs and acs-cli processes before overwriting binary (handles reinstall/update)
$acsProcs = Get-Process -Name "acs", "acs-cli" -ErrorAction SilentlyContinue
if ($acsProcs) {
    Info "Stopping running ACS processes..."
    $acsProcs | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    Ok "Processes stopped"
}

New-Item -ItemType Directory -Path "$INSTALL_DIR" -Force | Out-Null
$targetExe = Join-Path $INSTALL_DIR "acs.exe"
Copy-Item $TMP_FILE $targetExe -Force

# Clean up legacy acs-cli.exe if present
$legacyExe = Join-Path $INSTALL_DIR "acs-cli.exe"
if (Test-Path -LiteralPath "$legacyExe") {
    Remove-Item $legacyExe -Force -ErrorAction SilentlyContinue
}

Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
Ok "Installed: $targetExe"
Info "Initializing ACS CLI & environment..."

# --- Persona commands bootstrap ----------------------------------------------
# Idempotent: `acs persona deploy` writes ~/.claude/commands/*.md.
# Non-fatal: older pinned binaries may lack the subcommand — installer continues.
try {
    & "$targetExe" persona deploy 2>&1 | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Ok "Persona commands deployed"
    } else {
        Info "Persona deploy skipped (binary predates persona support)"
    }
} catch {
    Info "Persona deploy skipped: $_"
}

# --- PATH setup --------------------------------------------------------------
$userProfile = [Environment]::GetFolderPath("UserProfile")
$acsBin = $INSTALL_DIR
$envBin = Join-Path $userProfile ".acs\env\bin"
if (-not (Test-Path -LiteralPath "$envBin")) {
    New-Item -ItemType Directory -Path "$envBin" -Force | Out-Null
}

$currentPath = [Environment]::GetEnvironmentVariable("Path", "User")
$pathParts = @()
if ($currentPath) {
    $pathParts = $currentPath -split ';' | Where-Object { $_ -and -not (Test-Path -LiteralPath $_ -PathType Leaf) }
}

$targetDirs = @($acsBin, $envBin)
$newParts = @()
foreach ($dir in $targetDirs) {
    if ($newParts -notcontains $dir) {
        $newParts += $dir
    }
}
foreach ($part in $pathParts) {
    if ($newParts -notcontains $part) {
        $newParts += $part
    }
}

$updatedPath = $newParts -join ';'
if ($currentPath -ne $updatedPath) {
    Info "Persisting ACS binaries and isolated toolchain to user PATH..."
    [Environment]::SetEnvironmentVariable("Path", $updatedPath, "User")
    Ok "Added $acsBin and $envBin to user PATH"
}

foreach ($dir in $targetDirs) {
    if ($env:Path -notlike "*$dir*") {
        $env:Path = "$dir;$env:Path"
    }
}

# Broadcast WM_SETTINGCHANGE so other open shells pick it up
try {
    Add-Type -Namespace Win32 -Name NativeMethods -MemberDefinition '[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
    $HWND_BROADCAST = [IntPtr]0xffff
    $WM_SETTINGCHANGE = 0x1a
    $result = [UIntPtr]::Zero
    [Win32.NativeMethods]::SendMessageTimeout($HWND_BROADCAST, $WM_SETTINGCHANGE, [UIntPtr]::Zero, "Environment", 2, 5000, [ref]$result) | Out-Null
} catch { }

# --- Check Prerequisites & Configure Stack -----------------------------------
Write-Host ""
Info "Checking environment and prerequisites..."

$hasNodeOrBun = $false
if ((Get-Command "9router" -ErrorAction SilentlyContinue) -or `
    (Get-Command "bun" -ErrorAction SilentlyContinue) -or `
    (Get-Command "npm" -ErrorAction SilentlyContinue)) {
    $hasNodeOrBun = $true
}

$hasHeadroom = $false
if (Get-Command "headroom" -ErrorAction SilentlyContinue) {
    $hasHeadroom = $true
}

if ($hasNodeOrBun) {
    Ok "9router runtime available (Node/Bun found)"
} else {
    Info "npm/bun not found - 9router proxy auto-start disabled (install bun or npm to enable)"
}

if ($hasHeadroom) {
    Ok "headroom binary found"
} else {
    Info "headroom not found - context compression proxy auto-start disabled (optional)"
}

$auto9router = if ($hasNodeOrBun) { "true" } else { "false" }
$autoHeadroom = if ($hasHeadroom) { "true" } else { "false" }

# Helper: resilient config file writer (handles read-only attributes, transient locks, and permissions)
function Set-SafeConfigFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [string]$Content
    )

    # Fast path: if file exists and content is identical, skip write entirely
    if (Test-Path -LiteralPath $Path) {
        try {
            $current = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
            if ($current -eq $Content) {
                return $true
            }
        } catch { }

        # Clear ReadOnly flag if set by prior sessions, backup tools, or ACLs
        try {
            $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
            if ($item -and $item.IsReadOnly) {
                $item.IsReadOnly = $false
            }
        } catch { }
    }

    # Direct write with retry loop (handles transient locks e.g. AV scan or running processes)
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            [System.IO.File]::WriteAllText($Path, $Content, [System.Text.Encoding]::UTF8)
            return $true
        } catch {
            if ($attempt -lt 3) {
                Start-Sleep -Milliseconds (150 * $attempt)
            }
        }
    }

    # Fallback 1: Atomic write via temporary file replacement
    $parentDir = [System.IO.Path]::GetDirectoryName($Path)
    if ($parentDir -and -not (Test-Path -LiteralPath $parentDir)) {
        try { New-Item -ItemType Directory -Path $parentDir -Force | Out-Null } catch { }
    }
    $tmpFile = Join-Path $parentDir ("stack-cfg-tmp-" + [System.IO.Path]::GetRandomFileName() + ".json")
    try {
        [System.IO.File]::WriteAllText($tmpFile, $Content, [System.Text.Encoding]::UTF8)
        Copy-Item -LiteralPath $tmpFile -Destination $Path -Force -ErrorAction Stop
        Remove-Item -LiteralPath $tmpFile -Force -ErrorAction SilentlyContinue
        return $true
    } catch {
        Remove-Item -LiteralPath $tmpFile -Force -ErrorAction SilentlyContinue
        # Fallback 2: Set-Content -Force
        try {
            Set-Content -LiteralPath $Path -Value $Content -Encoding UTF8 -Force -ErrorAction Stop
            return $true
        } catch {
            return $false
        }
    }
}

$acsDataDir = Join-Path ([Environment]::GetFolderPath("UserProfile")) ".acs\data"
$acsRoot = Join-Path ([Environment]::GetFolderPath("UserProfile")) ".acs"
foreach ($dir in @($acsDataDir, $acsRoot)) {
    try {
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
        $cfgPath = Join-Path $dir "stack-config.json"
        if (-not (Test-Path -LiteralPath $cfgPath)) {
            $cfgContent = @"
{
  "auto_start": {
    "9router": $auto9router,
    "dashboard": true,
    "scheduler": true,
    "headroom": $autoHeadroom,
    "gateways": false
  }
}
"@
            $ok = Set-SafeConfigFile -Path $cfgPath -Content $cfgContent
            if (-not $ok) {
                Warn "Could not write initial $cfgPath (permissions restricted) - continuing setup"
            }
        } else {
            $existing = $null
            try {
                $existing = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::UTF8)
            } catch {
                $existing = Get-Content -LiteralPath $cfgPath -Raw -ErrorAction SilentlyContinue
            }
            if ($existing) {
                $updated = $existing
                if (-not $hasNodeOrBun) {
                    $updated = $updated -replace '"9router":\s*true', '"9router": false'
                }
                if (-not $hasHeadroom) {
                    $updated = $updated -replace '"headroom":\s*true', '"headroom": false'
                }
                if ($updated -ne $existing) {
                    $ok = Set-SafeConfigFile -Path $cfgPath -Content $updated
                    if (-not $ok) {
                        Warn "Could not update $cfgPath (permissions restricted) - continuing setup"
                    }
                }
            }
        }
    } catch {
        Warn "Could not configure $dir\stack-config.json ($($_.Exception.Message)) - continuing setup"
    }
}

# --- Configure Stack with License Verification -------------------------------
Write-Host ""
if ($resolvedModules) {
    Info "Configuring ACS agentic stack (pack: $resolvedPack, modules: $resolvedModules)..."
} elseif ($resolvedPack) {
    Info "Configuring ACS agentic stack (pack: $resolvedPack)..."
} else {
    Info "Configuring ACS agentic stack..."
}
$setupArgs = @()
if ($LicenseKey) {
    $setupArgs += "--license-key", $LicenseKey
}
if ($resolvedPack) {
    $setupArgs += "--pack", $resolvedPack
}
if ($resolvedModules) {
    $setupArgs += "--modules", $resolvedModules
}

$setupExitCode = 1
try {
    & "$targetExe" setup @setupArgs
    $setupExitCode = $LASTEXITCODE
} catch {
    $setupExitCode = 1
}

if ($setupExitCode -eq 0) {
    # --- Register as persistent service only after setup succeeds -----------
    Write-Host ""
    Info "Registering as persistent service..."
    try {
        $svcOutput = & $targetExe service install --force 2>&1
        if ($LASTEXITCODE -eq 0) {
            Ok "Service registered (auto-starts on login)"
        } else {
            Warn "Service registration skipped: $svcOutput"
            Info "You can register manually later: acs service install"
        }
    } catch {
        Warn "Service registration failed: $_"
        Info "You can register manually later: acs service install"
    }

    # Auto-start background stack
    try {
        & "$targetExe" start 2>&1 | Out-Null
        Ok "ACS background services started"
    } catch { }

    # --- Verify & Status -----------------------------------------------------
    Write-Host ""
    $acsVersion = & "$targetExe" version 2>$null
    if ($acsVersion) {
        $acsVersion = $acsVersion -replace '^(acs|acs-cli)\s*', ''
        Ok "acs v$acsVersion ready!"
    } else {
        Ok "Installed successfully!"
    }

    Write-Host ""
    Write-Host ("-" * 42)
    Write-Host "  ACS Installed & Configured Successfully!" -ForegroundColor Green
    Write-Host "  Dashboard: http://localhost:20130" -ForegroundColor Cyan
    Write-Host ("-" * 42)
    Write-Host ""
} else {
    Write-Host ""
    Warn "ACS binary installed, but stack setup was not completed."
    Info "To complete setup and activate your license, run:"
    Write-Host "    acs setup" -ForegroundColor Yellow
    Write-Host "  or: acs setup --license-key <YOUR_KEY>" -ForegroundColor Yellow
    Write-Host "  or: acs activate <YOUR_LICENSE_KEY>" -ForegroundColor Yellow
    if (-not $hasNodeOrBun) {
        Write-Host ""
        Info "Optional prerequisites for full AI stack (install anytime):"
        Info "  * 9router AI proxy: irm https://bun.sh/install.ps1 | iex"
    }
    Write-Host ""
}

} # end Install-ACS function

# --- Run with error capture ---------------------------------------------------
try {
    Install-ACS -TargetVersion $Version -LicenseKey $LicenseKey -DownloadCode $DownloadCode -Pack $Pack -Modules $Modules
} catch {
    Write-Host ""
    Write-Host ("-" * 36) -ForegroundColor Red
    Write-Host "  Installation failed: $_" -ForegroundColor Red
    Write-Host ("-" * 36) -ForegroundColor Red
    Write-Host ""
    Write-Host "  If this persists, contact support or try:" -ForegroundColor Yellow
    Write-Host "    pwsh -NoProfile -ExecutionPolicy Bypass -File install.ps1" -ForegroundColor Yellow
    Write-Host ""
    if ($PSCommandPath) {
        exit 1
    }
}

# Ensure PATH is available in the caller's session
$_acsDir = if ($env:ACS_INSTALL_DIR) { $env:ACS_INSTALL_DIR } else { Join-Path ([Environment]::GetFolderPath("UserProfile")) ".acs\bin" }
if ((Test-Path -LiteralPath (Join-Path $_acsDir "acs.exe")) -and ($env:Path -notlike "*$_acsDir*")) {
    $env:Path = "$_acsDir;$env:Path"
}
