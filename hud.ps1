# hud.ps1 - Modular ANSI TUI HUD for ACS Installer / Uninstaller (Windows)
# Mirrors tools/pipeline/hud.py: ASCII logo, single progress bar, spinner checklist,
# boxed LIVE LOG viewport, bottom random tip, and safe NO_COLOR/non-TTY fallback.

$script:AcsHudLogo = @(
    "    ___    ______ _____",
    "   /   |  / ____// ___/",
    "  / /| | / /     \__ \ ",
    " / ___ |/ /___  ___/ / ",
    "/_/  |_|\____/ /____/  "
)

$script:AcsHudSpinner = @("⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏")

$script:AcsHudTips = @(
    "Tip: Run 'acs doctor --check' anytime to audit stack health.",
    "Tip: Open http://localhost:20130 for the local ACS Dashboard.",
    "Tip: Run 'acs update' for ticketed, SHA-256 verified upgrades.",
    "Tip: Pass NO_COLOR=1 to disable ANSI styling in CI logs."
)

$script:AcsHudState = $null

function Test-AcsHudAnsi {
    if ($env:NO_COLOR) { return $false }
    try {
        if ([Console]::IsOutputRedirected) { return $false }
    } catch {
        return $false
    }
    return $true
}

function Initialize-AcsHud {
    param(
        [string[]]$Stages,
        [int]$LogHeight = 6
    )
    $useAnsi = Test-AcsHudAnsi
    $esc = [char]27
    $tip = $script:AcsHudTips | Get-Random
    $items = @()
    foreach ($s in $Stages) {
        $items += [pscustomobject]@{
            Title    = $s
            Status   = "pending" # pending | active | done | fail
            Detail   = ""
            Duration = ""
            StartAt  = $null
        }
    }
    $script:AcsHudState = [pscustomobject]@{
        UseAnsi    = $useAnsi
        Stages     = $items
        Logs       = New-Object System.Collections.Generic.List[string]
        TotalLogs  = 0
        LogHeight  = $LogHeight
        Percent    = 0
        SpinnerIdx = 0
        StartedAt  = [datetime]::UtcNow
        Tip        = $tip
        LastLines  = 0
    }
    if ($useAnsi) {
        $logoColors = @("36", "36", "34", "34", "35")
        Write-Host ""
        for ($i = 0; $i -lt $script:AcsHudLogo.Count; $i++) {
            $c = $logoColors[$i]
            Write-Host "  $esc[${c}m$($script:AcsHudLogo[$i])$esc[0m"
        }
        Write-Host "  $esc[1;37mAgnostic Config Suites  •  Sovereign Multi-Agent Stack$esc[0m"
        Write-Host ""
    } else {
        Write-Host ""
        Write-Host "  ACS - Agnostic Config Suites"
        Write-Host ""
    }
}

function Add-AcsHudLog {
    param(
        [string]$Message,
        [switch]$Render
    )
    if ($null -eq $script:AcsHudState) { return }
    $clean = ([string]$Message -replace "\x1b\[[0-9;?]*[A-Za-z]", "").Trim()
    if (-not $clean) { return }
    $script:AcsHudState.TotalLogs++
    $script:AcsHudState.Logs.Add($clean) | Out-Null
    while ($script:AcsHudState.Logs.Count -gt $script:AcsHudState.LogHeight) {
        $script:AcsHudState.Logs.RemoveAt(0)
    }
    if ($script:AcsHudState.UseAnsi) {
        if ($Render) {
            $script:AcsHudState.SpinnerIdx = ($script:AcsHudState.SpinnerIdx + 1) % $script:AcsHudSpinner.Count
            Render-AcsHud
        }
    } else {
        Write-Host "  $clean"
    }
}

function Set-AcsHudStage {
    param(
        [int]$Index,
        [ValidateSet("pending", "active", "done", "fail")]
        [string]$Status,
        [string]$Detail = "",
        [int]$Percent = -1,
        [string]$Title = ""
    )
    if ($null -eq $script:AcsHudState) { return }
    if ($Index -lt 0 -or $Index -ge $script:AcsHudState.Stages.Count) { return }
    $st = $script:AcsHudState.Stages[$Index]
    $now = [datetime]::UtcNow
    if ($Title -ne "") { $st.Title = $Title }
    if ($Status -eq "active" -and $null -eq $st.StartAt) {
        $st.StartAt = $now
    }
    if (($Status -eq "done" -or $Status -eq "fail") -and $null -ne $st.StartAt) {
        $sec = ($now - $st.StartAt).TotalSeconds
        $st.Duration = "{0:N1}s" -f $sec
    }
    $st.Status = $Status
    if ($Detail -ne "") { $st.Detail = $Detail }
    if ($Percent -ge 0) {
        $script:AcsHudState.Percent = [math]::Min(100, [math]::Max(0, $Percent))
    }
    if ($script:AcsHudState.UseAnsi) {
        $script:AcsHudState.SpinnerIdx = ($script:AcsHudState.SpinnerIdx + 1) % $script:AcsHudSpinner.Count
        Render-AcsHud
    } else {
        $mark = switch ($Status) { "done" { "[OK]" } "fail" { "[FAIL]" } "active" { "[...]" } default { "[ ]" } }
        $extra = if ($Detail) { " ($Detail)" } else { "" }
        Write-Host "  $mark $($st.Title)$extra"
    }
}

function Render-AcsHud {
    if ($null -eq $script:AcsHudState -or -not $script:AcsHudState.UseAnsi) { return }
    $s = $script:AcsHudState
    $esc = [char]27
    if ($s.LastLines -gt 0) {
        Write-Host -NoNewline "$esc[$($s.LastLines)A"
    }
    $out = New-Object System.Collections.Generic.List[string]
    $elapsed = ([datetime]::UtcNow - $s.StartedAt).TotalSeconds
    $pct = $s.Percent
    $barW = 25
    $filled = [math]::Min($barW, [math]::Floor(($pct * $barW) / 100.0))
    $bar = ("█" * $filled) + ("░" * ($barW - $filled))
    $etaStr = if ($pct -gt 2 -and $pct -lt 100) {
        $eta = [math]::Max(1, [math]::Round(($elapsed * (100 - $pct)) / $pct))
        "~${eta}s"
    } elseif ($pct -ge 100) { "0s" } else { "--" }
    $out.Add(("  $esc[36m[$bar]$esc[0m  $esc[1;37m{0,3}%$esc[0m  $esc[90m•$esc[0m  Elapsed: {1:N1}s  $esc[90m•$esc[0m  ETA: $etaStr" -f $pct, $elapsed))
    $out.Add("")

    $spin = $script:AcsHudSpinner[$s.SpinnerIdx]
    $titleCol = 50
    foreach ($st in $s.Stages) {
        $titlePad = if ($st.Title.Length -gt $titleCol) { $st.Title.Substring(0, $titleCol - 3) + "..." } else { $st.Title.PadRight($titleCol) }
        $line = switch ($st.Status) {
            "done"   { "  $esc[32m✓$esc[0m $titlePad $esc[90m$($st.Duration)$esc[0m" }
            "fail"   { "  $esc[31m✗$esc[0m $titlePad $esc[31m$($st.Duration)$esc[0m" }
            "active" {
                $d = if ($st.Detail) { " $esc[90m($($st.Detail))$esc[0m" } else { "" }
                "  $esc[33m$spin$esc[0m $esc[1;37m$($st.Title)$esc[0m$d"
            }
            default  { "  $esc[90mo $($st.Title)$esc[0m" }
        }
        $out.Add($line)
    }

    $out.Add("")
    $boxW = 64
    $hdr = if ($s.TotalLogs -gt 0) { " LIVE LOG ($($s.TotalLogs)) " } else { " LIVE LOG " }
    $out.Add("  $esc[90m┌─$hdr" + ("─" * [math]::Max(1, $boxW - $hdr.Length - 1)) + "┐$esc[0m")
    for ($i = 0; $i -lt $s.LogHeight; $i++) {
        $txt = if ($i -lt $s.Logs.Count) { $s.Logs[$i] } else { "" }
        if ($txt.Length -gt ($boxW - 2)) { $txt = $txt.Substring(0, $boxW - 5) + "..." }
        $out.Add("  $esc[90m│$esc[0m $esc[1;37m" + $txt.PadRight($boxW - 2) + "$esc[0m $esc[90m│$esc[0m")
    }
    $out.Add("  $esc[90m└" + ("─" * $boxW) + "┘$esc[0m")
    $out.Add("")
    $out.Add("  $esc[36m$($s.Tip)$esc[0m")

    foreach ($l in $out) {
        Write-Host "$l$esc[K"
    }
    $s.LastLines = $out.Count
}

function Invoke-AcsCacheCleanup {
    param([string]$AcsHome = (Join-Path $env:USERPROFILE ".acs"))
    $removed = @()
    $licPath = Join-Path $AcsHome "license.json"
    if (Test-Path $licPath) {
        try {
            $raw = Get-Content $licPath -Raw -ErrorAction Stop | ConvertFrom-Json
            if ($raw.valid -eq $false -or $raw.license_type -eq "unknown" -or $raw.licenseType -eq "unknown") {
                Remove-Item $licPath -Force -ErrorAction SilentlyContinue
                $removed += "stale invalid license.json"
            }
        } catch {
            Remove-Item $licPath -Force -ErrorAction SilentlyContinue
            $removed += "corrupt license.json"
        }
    }
    $binDir = Join-Path $AcsHome "bin"
    if (Test-Path $binDir) {
        Get-ChildItem $binDir -Filter "*.part" -ErrorAction SilentlyContinue | ForEach-Object {
            Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue
            $removed += $_.Name
        }
    }
    return $removed
}
