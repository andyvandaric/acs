<#
.SYNOPSIS
    Unit tests for zero-OOM streaming download and SHA-256 file verification in install.ps1.
.DESCRIPTION
    Extracts Invoke-StreamDownloadToFile and Test-Sha256File from ../install.ps1 via
    PowerShell AST and tests Case A (valid >1 MB stream + SHA-256), Case B (SHA-256 mismatch),
    and Case C (HTTP 500 error cleans partial .part file) against a local HttpListener.
#>
$ErrorActionPreference = "Stop"
$scriptPath = Join-Path $PSScriptRoot "..\install.ps1"

if (-not (Test-Path $scriptPath)) {
    Write-Error "Target file not found: $scriptPath"
    exit 1
}

function Info($msg) { Write-Host "  [info] $msg" -ForegroundColor DarkGray }
function Warn($msg) { Write-Host "  [warn] $msg" -ForegroundColor Yellow }

$parseErrors = $null
$tokens = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors -and $parseErrors.Count -gt 0) {
    Write-Error "AST parse errors in $scriptPath"
    exit 1
}

$funcs = $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
$streamFn = $funcs | Where-Object { $_.Name -eq "Invoke-StreamDownloadToFile" } | Select-Object -First 1
$shaFn = $funcs | Where-Object { $_.Name -eq "Test-Sha256File" } | Select-Object -First 1

if (-not $streamFn -or -not $shaFn) {
    Write-Host "[FAIL] Missing Invoke-StreamDownloadToFile or Test-Sha256File in install.ps1" -ForegroundColor Red
    exit 1
}

. ([scriptblock]::Create($streamFn.Extent.Text))
. ([scriptblock]::Create($shaFn.Extent.Text))

# Prepare >1 MB deterministic payload (1,258,291 bytes)
$payloadSize = 1258291
$payload = New-Object byte[] $payloadSize
for ($i = 0; $i -lt $payloadSize; $i++) {
    $payload[$i] = [byte]($i % 251)
}
$sha = [System.Security.Cryptography.SHA256]::Create()
try {
    $expectedSha = ([BitConverter]::ToString($sha.ComputeHash($payload)) -replace '-', '').ToLower()
} finally {
    $sha.Dispose()
}

# Pick a free TCP port
$tcp = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
$tcp.Start()
$port = $tcp.LocalEndpoint.Port
$tcp.Stop()

$prefix = "http://127.0.0.1:$port/"
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($prefix)
$listener.Start()

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("acs-stream-test-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tempDir -Force | Out-Null

# Background runspace to serve 2 requests (Case A: 200 OK >1MB, Case C: 500 Error)
$ps = [powershell]::Create()
[void]$ps.AddScript({
    param($Listener, $PayloadBytes)
    for ($reqIdx = 0; $reqIdx -lt 2; $reqIdx++) {
        $ctx = $Listener.GetContext()
        $resp = $ctx.Response
        if ($ctx.Request.RawUrl -eq "/ok.bin") {
            $resp.StatusCode = 200
            $resp.ContentType = "application/octet-stream"
            $resp.ContentLength64 = $PayloadBytes.Length
            $resp.OutputStream.Write($PayloadBytes, 0, $PayloadBytes.Length)
            $resp.OutputStream.Close()
        } else {
            $resp.StatusCode = 500
            $errBytes = [System.Text.Encoding]::UTF8.GetBytes("Internal Server Error")
            $resp.ContentLength64 = $errBytes.Length
            $resp.OutputStream.Write($errBytes, 0, $errBytes.Length)
            $resp.OutputStream.Close()
        }
    }
}).AddArgument($listener).AddArgument($payload)
$async = $ps.BeginInvoke()

$passed = 0
$failed = 0

try {
    $partPath = Join-Path $tempDir "acs-test.exe.part"

    # Case A: Valid stream + SHA-256 match
    Invoke-StreamDownloadToFile -Url "${prefix}ok.bin" -OutPath $partPath
    if ((Test-Path $partPath) -and ((Get-Item $partPath).Length -eq $payloadSize) -and (Test-Sha256File -Path $partPath -Expected $expectedSha)) {
        Write-Host "  [PASS] Case A: Valid >1 MB stream and SHA-256 match" -ForegroundColor Green
        $passed++
    } else {
        Write-Host "  [FAIL] Case A: Valid >1 MB stream or SHA-256 mismatch" -ForegroundColor Red
        $failed++
    }

    # Case B: SHA-256 mismatch
    $wrongSha = "0" * 64
    if (-not (Test-Sha256File -Path $partPath -Expected $wrongSha)) {
        Write-Host "  [PASS] Case B: SHA-256 mismatch returns false" -ForegroundColor Green
        $passed++
    } else {
        Write-Host "  [FAIL] Case B: SHA-256 mismatch unexpectedly returned true" -ForegroundColor Red
        $failed++
    }

    # Case C: HTTP 500 throws and cleans partial .part file
    $errPart = Join-Path $tempDir "acs-err.exe.part"
    $threw = $false
    try {
        Invoke-StreamDownloadToFile -Url "${prefix}err.bin" -OutPath $errPart
    } catch {
        $threw = $true
    }
    if ($threw -and (-not (Test-Path $errPart))) {
        Write-Host "  [PASS] Case C: HTTP 500 throws and cleans partial .part file" -ForegroundColor Green
        $passed++
    } else {
        Write-Host "  [FAIL] Case C: HTTP 500 threw=$threw, errPartExists=$(Test-Path $errPart)" -ForegroundColor Red
        $failed++
    }
} finally {
    try { $ps.EndInvoke($async) } catch {}
    $ps.Dispose()
    try { $listener.Stop(); $listener.Close() } catch {}
    Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue
}

Write-Host "Passed: $passed | Failed: $failed"
if ($failed -gt 0) { exit 1 }
exit 0
