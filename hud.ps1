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
    if ($env:ACS_HUD_FORCE_ANSI -eq "1") { return $true }
    try {
        if ([Console]::IsOutputRedirected) { return $false }
    } catch {
        return $false
    }
    return $true
}

function Test-AcsHudUtf8 {
    if ($env:ACS_HUD_ASCII -eq "1") { return $false }
    try {
        return ([Console]::OutputEncoding.CodePage -eq 65001)
    } catch {
        return $false
    }
}

function ConvertTo-AcsHudWrappedLines {
    param(
        [string]$Text,
        [int]$MaxWidth = 62
    )
    if ($MaxWidth -lt 16) { $MaxWidth = 16 }
    $out = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Text -or $Text -eq "") {
        $out.Add("") | Out-Null
        return $out
    }
    $clean = ([string]$Text -replace "\x1b\[[0-9;?]*[A-Za-z]", "" -replace "`r", "" -replace "`t", "  ")
    foreach ($para in ($clean -split "`n")) {
        if ($para.Length -le $MaxWidth) {
            $out.Add($para) | Out-Null
            continue
        }
        $cur = ""
        $words = $para -split '\s+' | Where-Object { $_ -ne "" }
        foreach ($word in $words) {
            if ($word.Length -gt $MaxWidth) {
                if ($cur -ne "") {
                    $out.Add($cur) | Out-Null
                    $cur = ""
                }
                for ($pos = 0; $pos -lt $word.Length; $pos += $MaxWidth) {
                    $len = [math]::Min($MaxWidth, $word.Length - $pos)
                    $out.Add($word.Substring($pos, $len)) | Out-Null
                }
                continue
            }
            if ($cur -eq "") {
                $cur = $word
            } elseif (($cur.Length + 1 + $word.Length) -le $MaxWidth) {
                $cur = "$cur $word"
            } else {
                $out.Add($cur) | Out-Null
                $cur = $word
            }
        }
        if ($cur -ne "") {
            $out.Add($cur) | Out-Null
        }
    }
    if ($out.Count -eq 0) { $out.Add("") | Out-Null }
    return $out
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

function Get-AcsHudWidth {
    $w = 80
    try {
        $cw = [Console]::WindowWidth
        if ($cw -gt 0) { $w = $cw }
    } catch {}
    return [math]::Max(40, $w)
}

function Limit-AcsHudPlain {
    param(
        [string]$Text,
        [int]$MaxLen
    )
    if ($MaxLen -le 0) { return "" }
    if ($null -eq $Text) { return "" }
    if ($Text.Length -le $MaxLen) { return $Text }
    if ($MaxLen -le 3) { return $Text.Substring(0, $MaxLen) }
    return $Text.Substring(0, $MaxLen - 3) + "..."
}

function Format-AcsHudSec {
    param([double]$Seconds)
    return $Seconds.ToString("F1", [System.Globalization.CultureInfo]::InvariantCulture) + "s"
}

function Add-AcsHudLog {
    param(
        [string]$Message,
        [switch]$Render
    )
    if ($null -eq $script:AcsHudState) { return }
    $clean = ([string]$Message -replace "\x1b\[[0-9;?]*[A-Za-z]", "" -replace "[\r\n]+", " ").Trim()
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
        $st.Duration = Format-AcsHudSec -Seconds $sec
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
        Write-Host -NoNewline "$esc[$($s.LastLines)A`r$esc[J"
    }
    $termW = Get-AcsHudWidth
    $maxLineW = [math]::Max(39, $termW - 1)
    $out = New-Object System.Collections.Generic.List[string]
    $elapsed = ([datetime]::UtcNow - $s.StartedAt).TotalSeconds
    $elapsedStr = Format-AcsHudSec -Seconds $elapsed
    $pct = $s.Percent
    $barW = [math]::Max(10, [math]::Min(25, $maxLineW - 44))
    $filled = [math]::Min($barW, [math]::Floor(($pct * $barW) / 100.0))
    $filledStr = "█" * $filled
    $emptyStr = "░" * ($barW - $filled)
    $etaStr = if ($pct -gt 2 -and $pct -lt 100) {
        $eta = [math]::Max(1, [math]::Round(($elapsed * (100 - $pct)) / $pct))
        "~${eta}s"
    } elseif ($pct -ge 100) { "0s" } else { "--" }
    $pctPad = $pct.ToString([System.Globalization.CultureInfo]::InvariantCulture).PadLeft(3)
    $out.Add("  $esc[36m[$filledStr$esc[90m$emptyStr$esc[36m]$esc[0m  $esc[1;37m$pctPad%$esc[0m  $esc[90m•$esc[0m  Elapsed: $elapsedStr  $esc[90m•$esc[0m  ETA: $etaStr")
    $out.Add("")

    $spin = $script:AcsHudSpinner[$s.SpinnerIdx]
    $titleCol = [math]::Max(20, [math]::Min(50, $maxLineW - 12))
    foreach ($st in $s.Stages) {
        $titlePad = (Limit-AcsHudPlain -Text $st.Title -MaxLen $titleCol).PadRight($titleCol)
        $line = switch ($st.Status) {
            "done"   { "  $esc[32m✓$esc[0m $titlePad $esc[90m$($st.Duration)$esc[0m" }
            "fail"   { "  $esc[31m✗$esc[0m $titlePad $esc[31m$($st.Duration)$esc[0m" }
            "active" {
                $availTitle = [math]::Max(12, $maxLineW - 6)
                $activeTitle = Limit-AcsHudPlain -Text $st.Title -MaxLen $availTitle
                $d = ""
                if ($st.Detail) {
                    $availDet = $maxLineW - (4 + $activeTitle.Length + 3)
                    if ($availDet -gt 4) {
                        $detTrim = Limit-AcsHudPlain -Text $st.Detail -MaxLen $availDet
                        $d = " $esc[90m($detTrim)$esc[0m"
                    }
                }
                "  $esc[33m$spin$esc[0m $esc[1;37m$activeTitle$esc[0m$d"
            }
            default  {
                $pendTitle = Limit-AcsHudPlain -Text $st.Title -MaxLen ([math]::Max(12, $maxLineW - 4))
                "  $esc[90mo $pendTitle$esc[0m"
            }
        }
        $out.Add($line)
    }

    $out.Add("")
    $boxW = [math]::Max(20, [math]::Min(64, $maxLineW - 4))
    $useUtf8 = Test-AcsHudUtf8
    if ($useUtf8) {
        $tl = "┌"; $tr = "┐"; $bl = "└"; $br = "┘"; $bh = "─"; $bv = "│"
    } else {
        $tl = "+"; $tr = "+"; $bl = "+"; $br = "+"; $bh = "-"; $bv = "|"
    }
    $hdr = if ($s.TotalLogs -gt 0) { " LIVE LOG ($($s.TotalLogs)) " } else { " LIVE LOG " }
    $hdr = Limit-AcsHudPlain -Text $hdr -MaxLen ($boxW - 2)
    $out.Add("  $esc[90m${tl}${bh}$hdr" + ($bh * [math]::Max(1, $boxW - $hdr.Length - 1)) + "${tr}$esc[0m")
    for ($i = 0; $i -lt $s.LogHeight; $i++) {
        $txt = if ($i -lt $s.Logs.Count) { $s.Logs[$i] } else { "" }
        $txt = Limit-AcsHudPlain -Text $txt -MaxLen ($boxW - 2)
        $out.Add("  $esc[90m${bv}$esc[0m $esc[1;37m" + $txt.PadRight($boxW - 2) + "$esc[0m $esc[90m${bv}$esc[0m")
    }
    $out.Add("  $esc[90m${bl}" + ($bh * $boxW) + "${br}$esc[0m")
    $out.Add("")
    $tipDisp = Limit-AcsHudPlain -Text $s.Tip -MaxLen ([math]::Max(16, $maxLineW - 2))
    $out.Add("  $esc[36m$tipDisp$esc[0m")

    foreach ($l in $out) {
        Write-Host "$l$esc[K"
    }
    $s.LastLines = $out.Count
}

function Show-AcsHudSummary {
    param(
        [ValidateSet("success", "partial", "error")]
        [string]$Status = "success",
        [string]$Title = "",
        [string[]]$Lines = @(),
        [string]$ErrorMessage = "",
        [string]$LogPath = "",
        [string]$Hint = ""
    )
    $useAnsi = Test-AcsHudAnsi
    $useUtf8 = Test-AcsHudUtf8
    $esc = [char]27
    $termW = Get-AcsHudWidth
    $maxLineW = [math]::Max(39, $termW - 1)
    $boxW = [math]::Max(20, [math]::Min(64, $maxLineW - 4))
    $innerW = $boxW - 2

    if ($useUtf8) {
        $tl = "┌"; $tr = "┐"; $bl = "└"; $br = "┘"; $bh = "─"; $bv = "│"
    } else {
        $tl = "+"; $tr = "+"; $bl = "+"; $br = "+"; $bh = "-"; $bv = "|"
    }

    if (-not $Title) {
        $Title = switch ($Status) {
            "success" { "SUCCESS" }
            "partial" { "COMPLETE WITH WARNINGS" }
            "error"   { "FAILED" }
        }
    }
    $tag = switch ($Status) {
        "success" { if ($useAnsi -and $useUtf8) { "✓" } else { "[OK]" } }
        "partial" { if ($useAnsi -and $useUtf8) { "▲" } else { "[WARN]" } }
        "error"   { if ($useAnsi -and $useUtf8) { "✗" } else { "[FAIL]" } }
    }
    $hdr = " $tag $Title "
    $hdr = Limit-AcsHudPlain -Text $hdr -MaxLen ($boxW - 2)
    $ruleLen = [math]::Max(1, $boxW - $hdr.Length - 1)

    $colorCode = switch ($Status) {
        "success" { "32" }
        "partial" { "33" }
        "error"   { "31" }
    }

    $allRows = New-Object System.Collections.Generic.List[string]
    if ($ErrorMessage) {
        foreach ($w in (ConvertTo-AcsHudWrappedLines -Text $ErrorMessage -MaxWidth $innerW)) {
            $allRows.Add($w) | Out-Null
        }
    }
    foreach ($ln in $Lines) {
        foreach ($w in (ConvertTo-AcsHudWrappedLines -Text ([string]$ln) -MaxWidth $innerW)) {
            $allRows.Add($w) | Out-Null
        }
    }
    if ($Hint) {
        $allRows.Add("") | Out-Null
        foreach ($w in (ConvertTo-AcsHudWrappedLines -Text $Hint -MaxWidth $innerW)) {
            $allRows.Add($w) | Out-Null
        }
    }
    if ($LogPath) {
        foreach ($w in (ConvertTo-AcsHudWrappedLines -Text "Log: $LogPath" -MaxWidth $innerW)) {
            $allRows.Add($w) | Out-Null
        }
    }
    if ($allRows.Count -eq 0) {
        $allRows.Add("") | Out-Null
    }

    Write-Host ""
    if ($useAnsi) {
        Write-Host ("  $esc[${colorCode}m${tl}${bh}$esc[1m$hdr$esc[0m$esc[${colorCode}m" + ($bh * $ruleLen) + "${tr}$esc[0m")
        foreach ($row in $allRows) {
            $padded = $row.PadRight($innerW)
            Write-Host "  $esc[${colorCode}m${bv}$esc[0m $esc[1;37m$padded$esc[0m $esc[${colorCode}m${bv}$esc[0m"
        }
        Write-Host ("  $esc[${colorCode}m${bl}" + ($bh * $boxW) + "${br}$esc[0m")
    } else {
        Write-Host ("  ${tl}${bh}$hdr" + ($bh * $ruleLen) + "${tr}")
        foreach ($row in $allRows) {
            $padded = $row.PadRight($innerW)
            Write-Host "  ${bv} $padded ${bv}"
        }
        Write-Host ("  ${bl}" + ($bh * $boxW) + "${br}")
    }
    Write-Host ""
}

function Invoke-AcsCacheCleanup {
    param(
        [string]$AcsHome = "",
        [string]$UserHome = ""
    )
    if ([string]::IsNullOrWhiteSpace($UserHome)) {
        if ($env:USERPROFILE) {
            $UserHome = $env:USERPROFILE
        } elseif ($env:HOME) {
            $UserHome = $env:HOME
        }
    }
    if ([string]::IsNullOrWhiteSpace($AcsHome) -and -not [string]::IsNullOrWhiteSpace($UserHome)) {
        $AcsHome = Join-Path $UserHome ".acs"
    }
    $removed = @()
    if (-not [string]::IsNullOrWhiteSpace($AcsHome)) {
        $licCandidates = @(
            (Join-Path $AcsHome "license.json"),
            (Join-Path $AcsHome "license\license.json")
        )
        foreach ($licPath in $licCandidates) {
            if (Test-Path $licPath) {
                try {
                    $rawText = Get-Content $licPath -Raw -ErrorAction Stop
                    if ([string]::IsNullOrWhiteSpace($rawText)) {
                        Remove-Item $licPath -Force -ErrorAction SilentlyContinue
                        $removed += "empty $([System.IO.Path]::GetFileName($licPath))"
                        continue
                    }
                    $raw = $rawText | ConvertFrom-Json -ErrorAction Stop
                    if ($raw.valid -eq $false -or $raw.license_type -eq "unknown" -or $raw.licenseType -eq "unknown") {
                        Remove-Item $licPath -Force -ErrorAction SilentlyContinue
                        $removed += "stale invalid $([System.IO.Path]::GetFileName($licPath))"
                    }
                } catch {
                    Remove-Item $licPath -Force -ErrorAction SilentlyContinue
                    $removed += "corrupt $([System.IO.Path]::GetFileName($licPath))"
                }
            }
        }
        $binDir = Join-Path $AcsHome "bin"
        if (Test-Path $binDir) {
            Get-ChildItem $binDir -Filter "*.part" -ErrorAction SilentlyContinue | ForEach-Object {
                Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue
                $removed += $_.Name
            }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($UserHome)) {
        $bomTargets = @(
            ([System.IO.Path]::Combine($UserHome, ".config", "opencode", "opencode.json")),
            ([System.IO.Path]::Combine($UserHome, ".config", "opencode", "opencode.jsonc")),
            ([System.IO.Path]::Combine($UserHome, ".acs", "config.json")),
            ([System.IO.Path]::Combine($UserHome, ".claude", "settings.json"))
        )
        foreach ($cfgPath in $bomTargets) {
            try {
                if (Test-Path -LiteralPath $cfgPath -PathType Leaf) {
                    $bytes = [System.IO.File]::ReadAllBytes($cfgPath)
                    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
                        $cleanLen = $bytes.Length - 3
                        $cleanBytes = New-Object byte[] $cleanLen
                        if ($cleanLen -gt 0) {
                            [System.Array]::Copy($bytes, 3, $cleanBytes, 0, $cleanLen)
                        }
                        [System.IO.File]::WriteAllBytes($cfgPath, $cleanBytes)
                        $removed += "Stripped UTF-8 BOM from $([System.IO.Path]::GetFileName($cfgPath))"
                    }
                }
            } catch {
                # Non-fatal: never abort installer on config cleanup error
            }
        }

        $hermesParent = Join-Path $UserHome ".hermes"
        $hermesAgent = Join-Path $hermesParent "hermes-agent"
        try {
            if ((Test-Path -LiteralPath $hermesParent -PathType Container) -and (Test-Path -LiteralPath $hermesAgent -PathType Container)) {
                $parentItem = Get-Item -LiteralPath $hermesParent -Force -ErrorAction Stop
                $agentItem = Get-Item -LiteralPath $hermesAgent -Force -ErrorAction Stop
                $isLink = [bool](($parentItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or ($agentItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint))
                if (-not $isLink) {
                    $hasPyproject = Test-Path -LiteralPath (Join-Path $hermesAgent "pyproject.toml") -PathType Leaf
                    $hasSetupPy = Test-Path -LiteralPath (Join-Path $hermesAgent "setup.py") -PathType Leaf
                    if (-not $hasPyproject -and -not $hasSetupPy) {
                        Remove-Item -LiteralPath $hermesAgent -Recurse -Force -ErrorAction SilentlyContinue
                        if (-not (Test-Path -LiteralPath $hermesAgent)) {
                            $removed += "Removed incomplete hermes-agent directory"
                        }
                    }
                }
            }
        } catch {
            # Non-fatal: never abort installer on hermes-agent cleanup error
        }
    }

    return $removed
}
