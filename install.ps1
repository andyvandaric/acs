# install.ps1 - Install ACS for Windows
# Usage: $env:ACS_DOWNLOAD_CODE="<CODE>"; irm https://dl.uikode.com/install.ps1 | iex
# Or:    $env:ACS_DOWNLOAD_CODE="<CODE>"; pwsh -NoProfile -ExecutionPolicy Bypass -File install.ps1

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
    Write-Host "  `$env:ACS_DOWNLOAD_CODE='<CODE>'; .\install.ps1 [options]"
    Write-Host "  `$env:ACS_DOWNLOAD_CODE='<CODE>'; irm https://dl.uikode.com/install.ps1 | iex"
    Write-Host ""
    Write-Host "Options:"
    Write-Host "  -Code, -c <code-8-chars>   Deprecated: argv-visible; prefer `$env:ACS_DOWNLOAD_CODE"
    Write-Host "  -Version, -v <version>     Install or rollback to specific version (e.g. v1.4.0 or 1.4.0)"
    Write-Host "  -LicenseKey, -k <key>      Deprecated: argv-visible; prefer `$env:ACS_LICENSE_KEY"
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
    } elseif (${env:ProgramFiles(x86)} -and (Test-Path -LiteralPath (Join-Path ${env:ProgramFiles(x86)} "PowerShell\7\pwsh.exe"))) {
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
                    Invoke-WebRequest -Uri "https://dl.uikode.com/install.ps1" -OutFile $tempScript -UseBasicParsing -TimeoutSec 30
                }
            }
            # Secrets travel via environment only: never in child argv
            # (-Code/-LicenseKey) and never interpolated into -Command.
            if ($Version) { $env:ACS_VERSION = $Version }
            if ($DownloadCode) { $env:ACS_DOWNLOAD_CODE = $DownloadCode }
            if ($LicenseKey) { $env:ACS_LICENSE_KEY = $LicenseKey }
            if ($Pack) { $env:ACS_PACK = $Pack }
            if ($Modules) { $env:ACS_MODULES = $Modules }
            $childArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $tempScript)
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
            # Env vars set above are inherited; -Command carries no secrets.
            & $pwshPath -NoProfile -ExecutionPolicy Bypass -Command "try { irm https://dl.uikode.com/install.ps1 | iex } catch { irm https://dl.uikode.com/acs/install.ps1 | iex }"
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
    $FALLBACK_CDN_BASE = "https://dl.uikode.com/$tag"
} else {
    $PRIMARY_CDN_BASE = "https://dl.uikode.com/acs"
    $FALLBACK_CDN_BASE = "https://dl.uikode.com"
}
$INSTALL_DIR = if ($env:ACS_INSTALL_DIR) { $env:ACS_INSTALL_DIR } else { Join-Path ([Environment]::GetFolderPath("UserProfile")) ".acs\bin" }

$isPS7 = ($PSVersionTable.PSVersion.Major -ge 7)
$markOk = if ($isPS7) { "`u{2705} " } else { "[OK] " }
$markWarn = if ($isPS7) { "`u{26A0}`u{FE0F}  " } else { "[WARN] " }
$markErr = if ($isPS7) { "`u{274C} " } else { "[ERR] " }
$markBolt = if ($isPS7) { "`u{26A1} " } else { ">> " }

# --- Load modular HUD (local sibling or Sovereign CDN) -----------------------
$script:AcsHudLoaded = $false
$script:AcsHudActive = $false
$script:AcsHudCurrentStage = -1
try {
    $localHud = if ($PSScriptRoot) { Join-Path $PSScriptRoot "hud.ps1" } else { $null }
    if ($localHud -and (Test-Path -LiteralPath $localHud)) {
        . $localHud
        $script:AcsHudLoaded = $true
    } else {
        $hudCode = Invoke-RestMethod -Uri "https://dl.uikode.com/hud.ps1" -UseBasicParsing -TimeoutSec 10
        if ($hudCode) {
            $hudText = ([string]$hudCode).TrimStart([char]0xFEFF)
            . ([scriptblock]::Create($hudText))
            $script:AcsHudLoaded = $true
        }
    }
} catch {
    $script:AcsHudLoaded = $false
}

function Set-HudStageSafe {
    param(
        [int]$Index,
        [string]$Status,
        [string]$Detail = "",
        [int]$Percent = -1,
        [string]$Title = ""
    )
    if ($script:AcsHudActive -and (Get-Command Set-AcsHudStage -ErrorAction SilentlyContinue)) {
        $script:AcsHudCurrentStage = $Index
        Set-AcsHudStage -Index $Index -Status $Status -Detail $Detail -Percent $Percent -Title $Title
    }
}

function Info($msg) {
    if ($script:AcsHudActive -and (Get-Command Add-AcsHudLog -ErrorAction SilentlyContinue)) {
        Add-AcsHudLog -Message $msg
    } else {
        Write-Host "  $msg"
    }
}
function Ok($msg) {
    if ($script:AcsHudActive -and (Get-Command Add-AcsHudLog -ErrorAction SilentlyContinue)) {
        Add-AcsHudLog -Message "OK: $msg"
    } else {
        Write-Host "$script:markOk$msg" -ForegroundColor Green
    }
}
function Warn($msg) {
    if ($script:AcsHudActive -and (Get-Command Add-AcsHudLog -ErrorAction SilentlyContinue)) {
        Add-AcsHudLog -Message "WARN: $msg"
    } else {
        Write-Host "$script:markWarn$msg" -ForegroundColor Yellow
    }
}
$script:AcsHudErrorLogged = $false
$script:AcsFailureHandled = $false
$script:AcsSetupLogFile = ""

function Show-InstallFailurePanel {
    param([string]$Message)
    $errText = ([string]$Message).Trim()
    if (-not $errText) { $errText = "Unknown installation error." }
    if ($script:AcsHudActive -and (Get-Command Add-AcsHudLog -ErrorAction SilentlyContinue)) {
        if (-not $script:AcsHudErrorLogged) {
            Add-AcsHudLog -Message "ERR: $errText"
            $script:AcsHudErrorLogged = $true
        }
        if ($script:AcsHudCurrentStage -ge 0 -and (Get-Command Set-AcsHudStage -ErrorAction SilentlyContinue)) {
            Set-AcsHudStage -Index $script:AcsHudCurrentStage -Status "fail"
        }
        $script:AcsHudActive = $false
    }
    $hintLines = New-Object System.Collections.Generic.List[string]
    if ($errText -match '(?i)(code tidak valid|kode tidak valid|\b403\b|download code)') {
        $hintLines.Add("Hint: Generate a fresh Download Code at https://uikode.com/member/id/download") | Out-Null
    }
    $hintLines.Add('Retry: $env:ACS_DOWNLOAD_CODE="<CODE>"; irm https://dl.uikode.com/install.ps1 | iex') | Out-Null
    $logRef = if ($script:AcsSetupLogFile -and (Test-Path -LiteralPath $script:AcsSetupLogFile)) { $script:AcsSetupLogFile } else { "" }
    if (Get-Command Show-AcsHudSummary -ErrorAction SilentlyContinue) {
        Show-AcsHudSummary -Status "error" -Title "FAILED" -ErrorMessage $errText -Hint ($hintLines -join "`n") -LogPath $logRef
    } else {
        Write-Host ""
        $w = 64
        $iw = $w - 2
        Write-Host ("  +" + "-" + " [FAIL] FAILED " + ("-" * ($w - 16)) + "+") -ForegroundColor Red
        Write-Host ("  | " + ($errText.Substring(0, [math]::Min($iw, $errText.Length))).PadRight($iw) + " |") -ForegroundColor Red
        if ($hintLines.Count -gt 0) {
            Write-Host ("  | " + "".PadRight($iw) + " |") -ForegroundColor Red
            foreach ($hl in $hintLines) {
                $hlTrim = $hl.Substring(0, [math]::Min($iw, $hl.Length))
                Write-Host ("  | " + $hlTrim.PadRight($iw) + " |") -ForegroundColor Yellow
            }
        }
        Write-Host ("  +" + ("-" * $w) + "+") -ForegroundColor Red
        Write-Host ""
    }
    $script:AcsFailureHandled = $true
}

function Err($msg) {
    if ($script:AcsHudActive -and $script:AcsHudCurrentStage -ge 0 -and (Get-Command Set-AcsHudStage -ErrorAction SilentlyContinue)) {
        Add-AcsHudLog -Message "ERR: $msg"
        Set-AcsHudStage -Index $script:AcsHudCurrentStage -Status "fail"
        $script:AcsHudActive = $false
    }
    $script:AcsHudErrorLogged = $true
    throw $msg
}

$script:AcsTips = @(
    "Tip: Use 'acs doctor --check' anytime to audit stack health.",
    "Tip: Open http://localhost:20130 for the local ACS Dashboard.",
    "Tip: Run 'acs update' for ticketed, SHA-256 verified upgrades.",
    "Tip: Pass NO_COLOR=1 to disable ANSI styling in CI logs."
)
$script:AcsTip = $script:AcsTips | Get-Random

function Write-DownloadBar {
    param([long]$Read, [long]$Total, [double]$ElapsedSec)
    if ($script:AcsHudActive -and $script:AcsHudState -and $script:AcsHudState.UseAnsi) {
        return
    }
    $mb = [math]::Round($Read / 1MB, 1)
    $speed = if ($ElapsedSec -gt 0.2) { [math]::Round(($Read / 1MB) / $ElapsedSec, 1) } else { 0.0 }
    if ($env:NO_COLOR -or [Console]::IsOutputRedirected) {
        return
    }
    $barW = 25
    if ($Total -gt 0) {
        $pct = [math]::Min(100, [math]::Floor(($Read * 100.0) / $Total))
        $totalMb = [math]::Round($Total / 1MB, 1)
        $filled = [math]::Min($barW, [math]::Floor(($pct * $barW) / 100.0))
        $bar = ("#" * $filled) + ("-" * ($barW - $filled))
        $eta = if ($speed -gt 0.1) { [math]::Max(0, [math]::Ceiling((($Total - $Read) / 1MB) / $speed)) } else { 0 }
        $line = "`r  [$bar] {0,3}%  {1,5:N1} / {2:N1} MB  |  {3:N1} MB/s  |  ETA {4}s   " -f $pct, $mb, $totalMb, $speed, $eta
    } else {
        $pos = ([int][math]::Floor($ElapsedSec * 6)) % $barW
        $chars = ("-" * $barW).ToCharArray()
        $chars[$pos] = '#'
        if ($pos + 1 -lt $barW) { $chars[$pos + 1] = '#' }
        $bar = -join $chars
        $line = "`r  [$bar]       {0,5:N1} MB  |  {1:N1} MB/s   " -f $mb, $speed
    }
    Write-Host -NoNewline $line -ForegroundColor Cyan
}

# --- Download Code & License Key Validation (Zero-Leak Gate) -----------------
try { # inner Install-ACS failure handler (keeps hud.ps1 functions in scope)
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
    throw "Download Code diperlukan untuk mengunduh biner resmi ACS Core. Login ke https://uikode.com/member/id/download dan klik 'Generate Download Code' (kode 8-karakter, berlaku 15 menit)."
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

# --- Initialize Modular HUD (or legacy banner fallback) ----------------------
if ($script:AcsHudLoaded -and (Get-Command Initialize-AcsHud -ErrorAction SilentlyContinue)) {
    $hudStages = @(
        "Cleanup stale local cache & temp files",
        "Fetch release manifest",
        "Request authorized download ticket",
        "Download $FILE_NAME",
        "Verify SHA-256 integrity & install binary",
        "Initialize ACS CLI & verify license",
        "Setup stack & final health check"
    )
    Initialize-AcsHud -Stages $hudStages -LogHeight 6
    $script:AcsHudActive = $true
} else {
    Write-Host ""
    Write-Host "    ___   ______________" -ForegroundColor Cyan
    Write-Host "   /   | / ____/ ____/" -ForegroundColor Cyan
    Write-Host "  / /| |/ /    \__ \  " -ForegroundColor Blue
    Write-Host " / ___ / /___ ___/ /  " -ForegroundColor Blue
    Write-Host "/_/  |_\____//____/   " -ForegroundColor Magenta
    Write-Host ""
    Write-Host "  Agnostic Config Suites  •  Sovereign Multi-Agent Stack" -ForegroundColor White
    Write-Host ("  " + ("-" * 54)) -ForegroundColor DarkGray
    Write-Host ""
}

# --- Stage 0: Cleanup stale local cache & temp files -------------------------
Set-HudStageSafe -Index 0 -Status "active" -Percent 5
if ($script:AcsHudLoaded -and (Get-Command Invoke-AcsCacheCleanup -ErrorAction SilentlyContinue)) {
    try {
        $cleaned = Invoke-AcsCacheCleanup
        if ($cleaned -and $cleaned.Count -gt 0) {
            Info "Cleaned stale cache: $($cleaned -join ', ')"
        } else {
            Info "Local cache clean"
        }
    } catch {
        Info "Cache cleanup skipped"
    }
} else {
    Info "Local cache check complete"
}
Set-HudStageSafe -Index 0 -Status "done" -Percent 10

if ($TargetVersion) {
    Info "Target Version: $tag (Pinned)"
}
Info "Platform: $PLATFORM"

# WHY: Zero-OOM 80 KB chunked streaming to unverified .part file before SHA-256
# verification; staging kanonis di LOCALAPPDATA (SSOT: repos/installer/install.ps1).
function Get-StagingDir {
    $base = $env:LOCALAPPDATA
    if (-not $base) { $base = $env:TEMP }
    $dir = Join-Path $base "ACS\staging\acs-install-$(Get-Random)"
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    return $dir
}

# --- Stage 1: Fetch manifest for SHA-256 integrity (Dual-Track) --------------
# The manifest is saved to a file and parsed/verified by the downloaded acs
# binary itself (--parse-install-manifest / --verify-install, chunk 8.3).
# No manifest = no expected SHA = hard fail before the single-use download
# code is consumed; SHA verification is never silently skipped.
Set-HudStageSafe -Index 1 -Status "active" -Percent 15
Info "Fetching release manifest..."

$TMP_DIR = Get-StagingDir
$MANIFEST_FILE = Join-Path $TMP_DIR "manifest.json"
$MANIFEST_URL = "$PRIMARY_CDN_BASE/manifest.json"
$FALLBACK_MANIFEST_URL = "$FALLBACK_CDN_BASE/manifest.json"
$EXPECTED_SHA = $null
$VERSION = $null

$manifestFetched = $false
try {
    Invoke-WebRequest -Uri $MANIFEST_URL -OutFile $MANIFEST_FILE -UseBasicParsing -TimeoutSec 15
    $manifestFetched = (Test-Path -LiteralPath $MANIFEST_FILE) -and ((Get-Item -LiteralPath $MANIFEST_FILE).Length -gt 0)
} catch {
    Warn "Primary CDN manifest fetch failed: $($_.Exception.Message)"
}
if (-not $manifestFetched) {
    Info "Attempting fallback CDN manifest..."
    try {
        Invoke-WebRequest -Uri $FALLBACK_MANIFEST_URL -OutFile $MANIFEST_FILE -UseBasicParsing -TimeoutSec 15
        $manifestFetched = (Test-Path -LiteralPath $MANIFEST_FILE) -and ((Get-Item -LiteralPath $MANIFEST_FILE).Length -gt 0)
    } catch {
        Warn "Fallback manifest also unavailable ($($_.Exception.Message))."
    }
}
if (-not $manifestFetched) {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "Release manifest unavailable from dl.uikode.com. SHA-256 verification cannot be skipped, so installation stops here (your download code was not used). Check the network and retry."
}

Info "Artifact: $FILE_NAME"
Set-HudStageSafe -Index 1 -Status "done" -Percent 20

function Update-HudDownloadProgress {
    param([long]$Read, [long]$Total, [double]$ElapsedSec)
    if (-not ($script:AcsHudActive -and $script:AcsHudState -and $script:AcsHudState.UseAnsi)) { return }
    $mb = [math]::Round($Read / 1MB, 1)
    $speed = if ($ElapsedSec -gt 0.2) { [math]::Round(($Read / 1MB) / $ElapsedSec, 1) } else { 0.0 }
    if ($Total -gt 0) {
        $totalMb = [math]::Round($Total / 1MB, 1)
        $frac = [math]::Min(1.0, $Read / [double]$Total)
        $overallPct = [int](30 + [math]::Floor($frac * 45))
        $eta = if ($speed -gt 0.1) { [math]::Max(0, [math]::Ceiling((($Total - $Read) / 1MB) / $speed)) } else { 0 }
        $detail = "{0:N1} / {1:N1} MB" -f $mb, $totalMb
        $logLine = "Streaming: {0:N1} / {1:N1} MB | {2:N1} MB/s | ETA {3}s" -f $mb, $totalMb, $speed, $eta
        Set-HudStageSafe -Index 3 -Status "active" -Percent $overallPct -Title "Download $FILE_NAME ($detail)"
        Add-AcsHudLog -Message $logLine -Render
    } else {
        $detail = "{0:N1} MB" -f $mb
        $logLine = "Streaming: {0:N1} MB | {1:N1} MB/s" -f $mb, $speed
        Set-HudStageSafe -Index 3 -Status "active" -Percent 50 -Title "Download $FILE_NAME ($detail)"
        Add-AcsHudLog -Message $logLine -Render
    }
}

function Get-ManifestExpectedSize {
    param([string]$ManifestPath, [string]$PlatformKey, [string]$ArtifactFile)
    if (-not $ManifestPath -or -not (Test-Path -LiteralPath $ManifestPath)) { return 0 }
    try {
        $m = Get-Content -LiteralPath $ManifestPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($m.artifacts -and $m.artifacts.$PlatformKey -and $m.artifacts.$PlatformKey.size) {
            return [long]$m.artifacts.$PlatformKey.size
        }
        if ($m.targets) {
            foreach ($t in $m.targets) {
                if (("$($t.os)-$($t.arch)" -eq $PlatformKey -or $t.file -eq $ArtifactFile) -and $t.size) {
                    return [long]$t.size
                }
            }
        }
    } catch {}
    return 0
}

function Invoke-StreamDownloadToFile {
    param(
        [string]$Url,
        [string]$OutPath,
        [string]$DeviceId = "",
        [long]$ExpectedSize = 0
    )
    $maxAttempts = 6
    $stallTimeoutMs = 60000
    $lastErr = $null

    for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
        $existingBytes = 0
        if (Test-Path -LiteralPath $OutPath) {
            try { $existingBytes = (Get-Item -LiteralPath $OutPath).Length } catch { $existingBytes = 0 }
        }
        if ($attempt -gt 1) {
            $delaySec = [math]::Min(10, $attempt * 2)
            if ($existingBytes -gt 0) {
                $resumeMb = [math]::Round($existingBytes / 1MB, 1)
                Warn "Resuming download at $resumeMb MB (attempt $attempt/$maxAttempts in ${delaySec}s)..."
            } else {
                Warn "Retrying download (attempt $attempt/$maxAttempts in ${delaySec}s)..."
            }
            Start-Sleep -Seconds $delaySec
        }

        # 1. On PowerShell 7+, use HttpClient streaming directly to FileStream (InfiniteTimeSpan + 60s per-read stall timeout)
        if ($PSVersionTable.PSVersion.Major -ge 7 -and $attempt -le ($maxAttempts - 1)) {
            try {
                $client = [System.Net.Http.HttpClient]::new()
                $client.Timeout = [System.Threading.Timeout]::InfiniteTimeSpan
                $reqMsg = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, $Url)
                if ($DeviceId) {
                    [void]$reqMsg.Headers.TryAddWithoutValidation("X-Device-Id", $DeviceId)
                }
                if ($existingBytes -gt 0) {
                    $reqMsg.Headers.Range = [System.Net.Http.Headers.RangeHeaderValue]::new($existingBytes, $null)
                }
                $hdrCts = [System.Threading.CancellationTokenSource]::new(30000)
                try {
                    try {
                        $resp = $client.SendAsync($reqMsg, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead, $hdrCts.Token).GetAwaiter().GetResult()
                    } finally {
                        $hdrCts.Dispose()
                    }
                    try {
                        if ($resp.StatusCode -eq [System.Net.HttpStatusCode]::RequestedRangeNotSatisfiable) {
                            if ($ExpectedSize -gt 0 -and $existingBytes -eq $ExpectedSize) {
                                return
                            }
                            Remove-Item -LiteralPath $OutPath -Force -ErrorAction SilentlyContinue
                            throw "HTTP 416 range mismatch (local=$existingBytes, expected=$ExpectedSize); restarting download from byte 0"
                        }
                        [void]$resp.EnsureSuccessStatusCode()
                        $isPartial = ($resp.StatusCode -eq [System.Net.HttpStatusCode]::PartialContent)
                        $respLen = $resp.Content.Headers.ContentLength
                        $total = if ($isPartial -and $resp.Content.Headers.ContentRange -and $resp.Content.Headers.ContentRange.Length) {
                            [long]$resp.Content.Headers.ContentRange.Length
                        } elseif ($isPartial -and $respLen -and $respLen -gt 0) {
                            [long]($existingBytes + $respLen)
                        } elseif (-not $isPartial -and $respLen -and $respLen -gt 0) {
                            [long]$respLen
                        } elseif ($ExpectedSize -gt 0) {
                            [long]$ExpectedSize
                        } else {
                            0
                        }
                        $totalMb = if ($total -gt 0) { [math]::Round($total / 1MB, 1) } else { 0 }
                        $stream = $resp.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
                        if ($isPartial -and $existingBytes -gt 0) {
                            $rangeStartOk = $false
                            if ($resp.Content.Headers.ContentRange -and $null -ne $resp.Content.Headers.ContentRange.From) {
                                $rangeStartOk = ([long]$resp.Content.Headers.ContentRange.From -eq $existingBytes)
                            }
                            if (-not $rangeStartOk) {
                                Remove-Item -LiteralPath $OutPath -Force -ErrorAction SilentlyContinue
                                throw "HTTP 206 Content-Range start mismatch (expected=$existingBytes); restarting download from byte 0"
                            }
                            $fs = [System.IO.File]::Open($OutPath, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
                            $read = [long]$existingBytes
                        } else {
                            $fs = [System.IO.File]::Create($OutPath)
                            $read = [long]0
                        }
                        $startRead = $read
                        $sw = [System.Diagnostics.Stopwatch]::StartNew()
                        try {
                            $buf = New-Object byte[] 81920
                            $lastMb = -1
                            $lastLogMb = [math]::Floor($read / 1MB)
                            $lastHudMs = -250
                            while ($true) {
                                $readCts = [System.Threading.CancellationTokenSource]::new($stallTimeoutMs)
                                try {
                                    $n = $stream.ReadAsync($buf, 0, $buf.Length, $readCts.Token).GetAwaiter().GetResult()
                                } finally {
                                    $readCts.Dispose()
                                }
                                if ($n -le 0) { break }
                                $fs.Write($buf, 0, $n)
                                $read += $n
                                $mb = [math]::Floor($read / 1MB)
                                $elapsed = [math]::Max(0.01, $sw.Elapsed.TotalSeconds)
                                $sessionBytes = [math]::Max(0, $read - $startRead)
                                if ($script:AcsHudActive -and $script:AcsHudState -and $script:AcsHudState.UseAnsi) {
                                    $nowMs = $sw.ElapsedMilliseconds
                                    if (($nowMs - $lastHudMs) -ge 250 -or ($total -gt 0 -and $read -ge $total)) {
                                        $lastHudMs = $nowMs
                                        Update-HudDownloadProgress -Read $read -Total $total -ElapsedSec $elapsed
                                    }
                                } else {
                                    if ($total -gt 0 -and $mb -ne $lastMb) {
                                        $lastMb = $mb
                                        $speedMb = [math]::Round(($sessionBytes / 1MB) / $elapsed, 2)
                                        Write-Progress -Activity "Downloading ACS Binary" -Status "$mb MB / $totalMb MB ($speedMb MB/s)" -PercentComplete ([math]::Min(100, ($read * 100 / $total)))
                                    }
                                    Write-DownloadBar -Read $read -Total $total -ElapsedSec $sw.Elapsed.TotalSeconds
                                    if ($mb -ge ($lastLogMb + 10) -and ($env:NO_COLOR -or [Console]::IsOutputRedirected)) {
                                        $lastLogMb = $mb
                                        if ($totalMb -gt 0) {
                                            Info "  Progress: $mb MB / $totalMb MB"
                                        } else {
                                            Info "  Progress: $mb MB"
                                        }
                                    }
                                }
                            }
                            if (-not $script:AcsHudActive -and -not ($env:NO_COLOR -or [Console]::IsOutputRedirected)) { Write-Host "" }
                            if (-not $script:AcsHudActive) { Write-Progress -Activity "Downloading ACS Binary" -Completed }
                            return
                        } finally {
                            $fs.Dispose()
                            $stream.Dispose()
                        }
                    } finally {
                        $resp.Dispose()
                    }
                } finally {
                    $reqMsg.Dispose()
                    $client.Dispose()
                }
            } catch {
                $lastErr = $_
                # Keep .part file so the next attempt can resume via HTTP Range.
                Warn "Stream interrupted ($($_.Exception.Message)); retrying with resume..."
                continue
            }
        }

        # 2. PowerShell 5.1 (and final PS7 fallback): HttpWebRequest chunked streaming directly to FileStream
        $req = [System.Net.HttpWebRequest]::Create($Url)
        $req.Timeout = 900000
        $req.ReadWriteTimeout = $stallTimeoutMs
        if ($DeviceId) {
            $req.Headers.Add("X-Device-Id", $DeviceId)
        }
        if ($existingBytes -gt 0) {
            $req.AddRange([long]$existingBytes)
        }
        $resp = $null
        $stream = $null
        $fs = $null
        try {
            $resp = $req.GetResponse()
            $isPartial = ($resp.StatusCode -eq [System.Net.HttpStatusCode]::PartialContent)
            $respLen = $resp.ContentLength
            $contentRangeHeader = $resp.Headers["Content-Range"]
            $totalFromRange = 0
            if ($isPartial -and $contentRangeHeader -and ($contentRangeHeader -match '/(\d+)$')) {
                $totalFromRange = [long]$Matches[1]
            }
            $total = if ($totalFromRange -gt 0) {
                $totalFromRange
            } elseif ($isPartial -and $respLen -gt 0) {
                [long]($existingBytes + $respLen)
            } elseif (-not $isPartial -and $respLen -gt 0) {
                [long]$respLen
            } elseif ($ExpectedSize -gt 0) {
                [long]$ExpectedSize
            } else {
                0
            }
            $totalMb = if ($total -gt 0) { [math]::Round($total / 1MB, 1) } else { 0 }
            $stream = $resp.GetResponseStream()
            if ($isPartial -and $existingBytes -gt 0) {
                $rangeStartOk = $false
                if ($contentRangeHeader -and ($contentRangeHeader -match '^bytes\s+(\d+)-')) {
                    $rangeStartOk = ([long]$Matches[1] -eq $existingBytes)
                }
                if (-not $rangeStartOk) {
                    Remove-Item -LiteralPath $OutPath -Force -ErrorAction SilentlyContinue
                    throw "HTTP 206 Content-Range start mismatch (expected=$existingBytes); restarting download from byte 0"
                }
                $fs = [System.IO.File]::Open($OutPath, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
                $read = [long]$existingBytes
            } else {
                $fs = [System.IO.File]::Create($OutPath)
                $read = [long]0
            }
            $startRead = $read
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $buf = New-Object byte[] 81920
            $lastMb = -1
            $lastLogMb = [math]::Floor($read / 1MB)
            $lastHudMs = -250
            while (($n = $stream.Read($buf, 0, $buf.Length)) -gt 0) {
                $fs.Write($buf, 0, $n)
                $read += $n
                $mb = [math]::Floor($read / 1MB)
                $elapsed = [math]::Max(0.01, $sw.Elapsed.TotalSeconds)
                $sessionBytes = [math]::Max(0, $read - $startRead)
                if ($script:AcsHudActive -and $script:AcsHudState -and $script:AcsHudState.UseAnsi) {
                    $nowMs = $sw.ElapsedMilliseconds
                    if (($nowMs - $lastHudMs) -ge 250 -or ($total -gt 0 -and $read -ge $total)) {
                        $lastHudMs = $nowMs
                        Update-HudDownloadProgress -Read $read -Total $total -ElapsedSec $elapsed
                    }
                } else {
                    if ($total -gt 0 -and $mb -ne $lastMb) {
                        $lastMb = $mb
                        $speedMb = [math]::Round(($sessionBytes / 1MB) / $elapsed, 2)
                        Write-Progress -Activity "Downloading ACS Binary" -Status "$mb MB / $totalMb MB ($speedMb MB/s)" -PercentComplete ([math]::Min(100, ($read * 100 / $total)))
                    }
                    Write-DownloadBar -Read $read -Total $total -ElapsedSec $sw.Elapsed.TotalSeconds
                    if ($mb -ge ($lastLogMb + 10) -and ($env:NO_COLOR -or [Console]::IsOutputRedirected)) {
                        $lastLogMb = $mb
                        if ($totalMb -gt 0) {
                            Info "  Progress: $mb MB / $totalMb MB"
                        } else {
                            Info "  Progress: $mb MB"
                        }
                    }
                }
            }
            if (-not $script:AcsHudActive -and -not ($env:NO_COLOR -or [Console]::IsOutputRedirected)) { Write-Host "" }
            if (-not $script:AcsHudActive) { Write-Progress -Activity "Downloading ACS Binary" -Completed }
            return
        } catch [System.Net.WebException] {
            $weResp = $_.Exception.Response
            if ($weResp -and $weResp.StatusCode -eq [System.Net.HttpStatusCode]::RequestedRangeNotSatisfiable) {
                if ($ExpectedSize -gt 0 -and $existingBytes -eq $ExpectedSize) {
                    return
                }
                Remove-Item -LiteralPath $OutPath -Force -ErrorAction SilentlyContinue
            }
            $lastErr = $_
            # Keep .part file across retries so resume can pick up from last written byte.
            if ($attempt -lt $maxAttempts) {
                Warn "Stream interrupted ($($_.Exception.Message)); retrying with resume..."
            }
        } catch {
            $lastErr = $_
            if ($attempt -lt $maxAttempts) {
                Warn "Stream interrupted ($($_.Exception.Message)); retrying with resume..."
            }
        } finally {
            if ($fs) { $fs.Dispose() }
            if ($stream) { $stream.Dispose() }
            if ($resp) { $resp.Close() }
        }
    }

    if ($lastErr) { throw $lastErr }
    throw "Download stream failed after $maxAttempts attempts."
}

# --- Stage 2: Download binary (Authorized Ticket Stream) ---------------------
# WHY: Zero-leak gate — direct static downloads are prohibited. Binary is streamed
# only to clients holding a valid single-use ticket bound to their terminal IP.
Set-HudStageSafe -Index 2 -Status "active" -Percent 25
$TMP_PART = Join-Path $TMP_DIR "$FILE_NAME.part"
$TMP_FILE = Join-Path $TMP_DIR $FILE_NAME

$API_BASE = if ($env:ACS_API_URL) { $env:ACS_API_URL.TrimEnd('/') } else { "https://api.uikode.com" }
Info "Requesting authorized download ticket from $API_BASE..."

function Get-DeterministicDeviceId {
    $raw = ""
    try {
        $reg = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Cryptography" -Name "MachineGuid" -ErrorAction Stop
        if ($reg -and $reg.MachineGuid) { $raw = [string]$reg.MachineGuid }
    } catch {}
    if (-not $raw) {
        $raw = "$env:COMPUTERNAME-$env:PROCESSOR_IDENTIFIER-$env:USERNAME"
    }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes("acs-dl:$raw")
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash($bytes)
        return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLower().Substring(0, 32)
    } finally {
        $sha.Dispose()
    }
}

$DEVICE_ID = Get-DeterministicDeviceId

$ticketPayload = @{
    platform = $PLATFORM
    product = "acs-core"
    device_id = $DEVICE_ID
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
$DownloadCode = $null
Remove-Item Env:ACS_DOWNLOAD_CODE -ErrorAction SilentlyContinue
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
if (-not $LicenseKey -and $ticketResp.data.license_key) {
    $LicenseKey = [string]$ticketResp.data.license_key
    $env:ACS_LICENSE_KEY = $LicenseKey
}
$DOWNLOAD_STREAM_URL = if ($downloadPath.StartsWith("http")) { $downloadPath } else { "$API_BASE$downloadPath" }
Ok "Download ticket verified (expires in $($ticketResp.data.expires_in_seconds)s)"
Set-HudStageSafe -Index 2 -Status "done" -Percent 30

# --- Stage 3: Download binary via authorized secure stream -------------------
Set-HudStageSafe -Index 3 -Status "active" -Percent 30
Info "Downloading $FILE_NAME via authorized secure stream..."

$EXPECTED_SIZE = Get-ManifestExpectedSize -ManifestPath $MANIFEST_FILE -PlatformKey $PLATFORM -ArtifactFile $FILE_NAME
try {
    Invoke-StreamDownloadToFile -Url $DOWNLOAD_STREAM_URL -OutPath $TMP_PART -DeviceId $DEVICE_ID -ExpectedSize $EXPECTED_SIZE
} catch {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "Unduhan stream biner gagal: $($_.Exception.Message)"
}

$partSize = if (Test-Path -LiteralPath "$TMP_PART") { (Get-Item -LiteralPath "$TMP_PART").Length } else { 0 }
if ($partSize -lt 1000000) {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "Unduhan biner gagal: ukuran file terlalu kecil atau kosong ($partSize bytes)."
}
$dlPartMB = [math]::Round($partSize / 1MB, 1)
Set-HudStageSafe -Index 3 -Status "done" -Percent 75 -Title "Download $FILE_NAME ($dlPartMB MB)"

# --- Stage 4: Verify SHA-256 via the downloaded binary (chunk 8.3 surface) ---
# Sequence, never an alternative: the binary parses the manifest and
# self-verifies; any failure (parse error, mismatch, binary cannot run)
# hard-fails before anything is copied into the install dir. There is no
# in-script SHA fallback and no silent skip. The .part is first renamed to
# its .exe name inside staging so Windows can execute the self-check.
Set-HudStageSafe -Index 4 -Status "active" -Percent 78
Move-Item -LiteralPath "$TMP_PART" -Destination "$TMP_FILE" -Force
Info "Verifying SHA-256 integrity (acs --parse-install-manifest + --verify-install)..."
$parsedManifest = $null
try {
    $parsedJson = & "$TMP_FILE" --parse-install-manifest "$MANIFEST_FILE" 2>&1
    if ($LASTEXITCODE -ne 0) {
        $parseErrText = ($parsedJson | Out-String).Trim()
        if ($parseErrText) { Warn "Manifest parse output: $parseErrText" }
        throw "parse exit $LASTEXITCODE"
    }
    $parsedManifest = ($parsedJson -join "`n") | ConvertFrom-Json
} catch {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "Manifest parse failed (see PARSE_* error above). SHA-256 verification cannot be skipped; installation aborted before install."
}
$VERSION = $parsedManifest.version
$EXPECTED_SHA = $parsedManifest.expected_sha256
if (-not $EXPECTED_SHA) {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "PARSE_FIELD_MISSING: expected_sha256 absent for $PLATFORM. SHA-256 verification cannot be skipped; installation aborted before install."
}
if ($VERSION) {
    Ok "Latest version: v$VERSION"
    Set-HudStageSafe -Index 1 -Status "done" -Title "Fetch release manifest (v$VERSION)"
}
$verifyOut = & "$TMP_FILE" --verify-install "$TMP_FILE" "$MANIFEST_FILE" 2>&1
$verifyExit = $LASTEXITCODE
if ($verifyOut) {
    foreach ($vline in $verifyOut) {
        $vstr = ([string]$vline).Trim()
        if ($vstr) { Info $vstr }
    }
}
if ($verifyExit -ne 0) {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "SHA-256 verification failed (see VERIFY_* error above). Installation aborted before install."
}
Ok "SHA-256 verified"

$dlSize = (Get-Item -LiteralPath "$TMP_FILE").Length
if ($dlSize -lt 1000000) {
    Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
    Err "Download failed: file too small ($dlSize bytes)."
}
$dlMB = [math]::Round($dlSize / 1MB, 1)
Ok "Download complete ($dlMB MB)"

# --- Install -----------------------------------------------------------------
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
try {
    Copy-Item $TMP_FILE $targetExe -Force -ErrorAction Stop
} catch {
    # Atomic swap fallback when acs.exe is still locked by AV or a slow-exiting child process
    $oldExe = "$targetExe.old"
    if (Test-Path -LiteralPath $oldExe) {
        try { Remove-Item $oldExe -Force -ErrorAction Stop } catch { $oldExe = "$targetExe.old.$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())" }
    }
    if (Test-Path -LiteralPath $targetExe) {
        Rename-Item -LiteralPath $targetExe -NewName (Split-Path -Leaf $oldExe) -Force -ErrorAction Stop
    }
    try {
        Copy-Item $TMP_FILE $targetExe -Force -ErrorAction Stop
    } catch {
        if (Test-Path -LiteralPath $oldExe) {
            Rename-Item -LiteralPath $oldExe -NewName "acs.exe" -Force -ErrorAction SilentlyContinue
        }
        throw
    }
    Remove-Item $oldExe -Force -ErrorAction SilentlyContinue
}

# Clean up legacy acs-cli.exe if present
$legacyExe = Join-Path $INSTALL_DIR "acs-cli.exe"
if (Test-Path -LiteralPath "$legacyExe") {
    Remove-Item $legacyExe -Force -ErrorAction SilentlyContinue
}

Remove-Item -Recurse -Force -LiteralPath "$TMP_DIR" -ErrorAction SilentlyContinue
Ok "Installed: $targetExe"
Set-HudStageSafe -Index 4 -Status "done" -Percent 85

# --- Stage 5: Initialize ACS CLI & verify license ----------------------------
Set-HudStageSafe -Index 5 -Status "active" -Percent 88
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

# --- Check Prerequisites (advisory only) -------------------------------------
# Probe verdicts here are advisory: they never persist auto_start=false.
# stack-config.json is written once, after setup, from the post-setup
# re-probe (phase 07 single-writer rule); this script never writes it.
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
    Info "npm/bun not found yet (advisory) - setup installs/re-probes runtimes and owns the final stack-config"
}

if ($hasHeadroom) {
    Ok "headroom binary found"
} else {
    Info "headroom not found yet (advisory, optional) - setup re-probes and owns the final stack-config"
}

if ($LicenseKey) {
    Info "License key ready for auto-activation during setup"
}
Set-HudStageSafe -Index 5 -Status "done" -Percent 85

# --- Stage 6: Configure Stack with License Verification ----------------------
Set-HudStageSafe -Index 6 -Status "active" -Percent 86
if ($resolvedModules) {
    Info "Configuring ACS agentic stack (pack: $resolvedPack, modules: $resolvedModules)..."
} elseif ($resolvedPack) {
    Info "Configuring ACS agentic stack (pack: $resolvedPack)..."
} else {
    Info "Configuring ACS agentic stack..."
}
$setupArgs = @()
# License key reaches setup via env only, never in setup argv.
if ($resolvedPack) {
    $setupArgs += "--pack", $resolvedPack
}
if ($resolvedModules) {
    $setupArgs += "--modules", $resolvedModules
}

$setupLogDir = Join-Path $userProfile ".acs\logs"
$setupLogFile = Join-Path $setupLogDir "install-setup.log"
try {
    if (-not (Test-Path -LiteralPath $setupLogDir)) {
        New-Item -ItemType Directory -Path $setupLogDir -Force | Out-Null
    }
} catch {
    $setupLogFile = Join-Path $env:TEMP "acs-install-setup.log"
}
$script:AcsSetupLogFile = $setupLogFile

$licenseActivated = $false
$setupWarnings = New-Object System.Collections.Generic.List[string]
$setupExitCode = 1
$priorLicenseEnv = $env:ACS_LICENSE_KEY
$logWriter = $null
try {
    if ($LicenseKey) { $env:ACS_LICENSE_KEY = $LicenseKey }
    try {
        $logWriter = New-Object System.IO.StreamWriter($setupLogFile, $false, (New-Object System.Text.UTF8Encoding($false)))
        $logWriter.AutoFlush = $true
    } catch {
        $logWriter = $null
    }

    & "$targetExe" setup @setupArgs 2>&1 | ForEach-Object {
        $rawChunk = [string]$_
        if ($logWriter) { $logWriter.WriteLine($rawChunk) }
        $segments = $rawChunk -split "[\r\n]+"
        foreach ($seg in $segments) {
            $cleanLine = ($seg -replace "\x1b\[[0-9;?]*[A-Za-z]", "").Trim()
            if (-not $cleanLine) { continue }
            if ($cleanLine -match '\[(\d+)/(\d+)\]\s+(\S+)') {
                $curStep = [int]$Matches[1]
                $totStep = [int]$Matches[2]
                $stepName = $Matches[3]
                if ($totStep -gt 0) {
                    $stepPct = [math]::Min(99, 86 + [math]::Floor(($curStep / $totStep) * 13))
                    Set-HudStageSafe -Index 6 -Status "active" -Detail "$curStep/$totStep $stepName" -Percent $stepPct
                }
            }
            if ($cleanLine -match '(?i)license.*(active|activated|valid)' -and $cleanLine -notmatch '(?i)invalid|not active|not valid') {
                $licenseActivated = $true
            }
            if ($cleanLine -match '(?i)(^WARN\b|\[WARN\]|error:|failed)') {
                if ($setupWarnings.Count -lt 5) { $setupWarnings.Add($cleanLine) | Out-Null }
            }
            if ($script:AcsHudActive -and (Get-Command Add-AcsHudLog -ErrorAction SilentlyContinue)) {
                Add-AcsHudLog -Message $cleanLine -Render
            } else {
                Write-Host "  $cleanLine"
            }
        }
    }
    $setupExitCode = $LASTEXITCODE
} catch {
    $setupExitCode = 1
    $errLine = "Setup error: $($_.Exception.Message)"
    if ($logWriter) { $logWriter.WriteLine($errLine) }
    if ($script:AcsHudActive -and (Get-Command Add-AcsHudLog -ErrorAction SilentlyContinue)) {
        Add-AcsHudLog -Message $errLine -Render
    }
} finally {
    if ($logWriter) { $logWriter.Dispose() }
    if ($null -eq $priorLicenseEnv) {
        Remove-Item Env:ACS_LICENSE_KEY -ErrorAction SilentlyContinue
    } else {
        $env:ACS_LICENSE_KEY = $priorLicenseEnv
    }
    $LicenseKey = $null
}

if ($setupExitCode -eq 0) {
    # --- Register as persistent service only after setup succeeds -----------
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
    $acsVersion = & "$targetExe" version 2>$null
    if ($acsVersion) {
        $acsVersion = $acsVersion -replace '^(acs|acs-cli)\s*', ''
        Ok "acs v$acsVersion ready!"
    } else {
        Ok "Installed successfully!"
    }
    Set-HudStageSafe -Index 6 -Status "done" -Detail "ready" -Percent 100
    $script:AcsHudActive = $false

    $summaryLines = @(
        "Dashboard : http://localhost:20130",
        "9router   : http://localhost:20128",
        "Status    : $(if ($acsVersion) { "acs v$acsVersion ready (license active)" } else { "Installed & configured (license active)" })",
        "Next step : acs doctor --check"
    )
    if (Get-Command Show-AcsHudSummary -ErrorAction SilentlyContinue) {
        Show-AcsHudSummary -Status "success" -Title "SUCCESS" -Lines $summaryLines -LogPath $setupLogFile
    } else {
        Write-Host ""
        Write-Host "  [OK] ACS Installed & Configured Successfully! Dashboard: http://localhost:20130" -ForegroundColor Green
        Write-Host ""
    }
} else {
    try {
        $licOut = & "$targetExe" license status 2>&1 | Out-String
        if ($licOut -match 'VALID' -and $licOut -notmatch 'INVALID') { $licenseActivated = $true }
    } catch {}
    Set-HudStageSafe -Index 6 -Status "fail" -Detail "exit $setupExitCode"
    $script:AcsHudActive = $false

    $summaryLines = New-Object System.Collections.Generic.List[string]
    if ($licenseActivated) {
        $summaryLines.Add("ACS binary installed and license is active, but some optional setup steps reported issues.") | Out-Null
        $summaryLines.Add("Next step : acs doctor --check") | Out-Null
    } else {
        $summaryLines.Add("ACS binary installed, but some setup steps reported issues.") | Out-Null
        $summaryLines.Add("To complete setup and activate your license, run:") | Out-Null
        $summaryLines.Add("  acs setup") | Out-Null
        $summaryLines.Add("  or: acs setup --license-key <YOUR_KEY>") | Out-Null
        $summaryLines.Add("  or: acs activate <YOUR_LICENSE_KEY>") | Out-Null
    }
    if ($setupWarnings.Count -gt 0) {
        $summaryLines.Add("") | Out-Null
        $summaryLines.Add("Recent warnings/errors:") | Out-Null
        foreach ($w in ($setupWarnings | Select-Object -First 3)) {
            $summaryLines.Add("  - $w") | Out-Null
        }
    }
    if (-not $hasNodeOrBun) {
        $summaryLines.Add("") | Out-Null
        $summaryLines.Add("Optional 9router AI proxy: irm https://bun.sh/install.ps1 | iex") | Out-Null
    }
    if (Get-Command Show-AcsHudSummary -ErrorAction SilentlyContinue) {
        Show-AcsHudSummary -Status "partial" -Title "COMPLETE WITH WARNINGS" -Lines @($summaryLines) -LogPath $setupLogFile
    } else {
        Write-Host ""
        Write-Host "  [WARN] Setup incomplete. Log: $setupLogFile" -ForegroundColor Yellow
        Write-Host ""
    }
}

} catch {
    Show-InstallFailurePanel -Message ([string]$_.Exception.Message)
    throw
}

} # end Install-ACS function

# --- Run with error capture ---------------------------------------------------
try {
    Install-ACS -TargetVersion $Version -LicenseKey $LicenseKey -DownloadCode $DownloadCode -Pack $Pack -Modules $Modules
} catch {
    if (-not $script:AcsFailureHandled) {
        $errText = ([string]$_.Exception.Message).Trim()
        if (-not $errText) { $errText = ([string]$_).Trim() }
        Write-Host ""
        $w = 64
        $iw = $w - 2
        Write-Host ("  +" + "-" + " [FAIL] FAILED " + ("-" * ($w - 16)) + "+") -ForegroundColor Red
        Write-Host ("  | " + ($errText.Substring(0, [math]::Min($iw, $errText.Length))).PadRight($iw) + " |") -ForegroundColor Red
        Write-Host ("  +" + ("-" * $w) + "+") -ForegroundColor Red
        Write-Host ""
    }
    if ($PSCommandPath) {
        exit 1
    }
}

# Ensure PATH is available in the caller's session
$_acsDir = if ($env:ACS_INSTALL_DIR) { $env:ACS_INSTALL_DIR } else { Join-Path ([Environment]::GetFolderPath("UserProfile")) ".acs\bin" }
if ((Test-Path -LiteralPath (Join-Path $_acsDir "acs.exe")) -and ($env:Path -notlike "*$_acsDir*")) {
    $env:Path = "$_acsDir;$env:Path"
}
