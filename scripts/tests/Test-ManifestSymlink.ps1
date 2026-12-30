<#
.SYNOPSIS
  Regression test: a manifest entry that reaches outside the project root
  through a symlink/reparse point must be rejected by
  verify-phase1-windows.ps1.

.DESCRIPTION
  Builds a throwaway fixture under the system temp directory: a project
  whose MANIFEST.sha256 lists "link.txt", where link.txt is a symlink to a
  file outside the project root. The hash in the manifest matches the
  outside file, so only the reparse-point validation can reject it.

  Exit codes: 0 = PASS (entry rejected as ESCAPES-ROOT),
              1 = FAIL (entry was not rejected),
              3 = NOT RUN (symlink creation not permitted on this machine,
                  e.g. missing privilege / Developer Mode off).
#>
[CmdletBinding()]
param(
    [string]$VerifyScript = (Join-Path $PSScriptRoot "..\verify-phase1-windows.ps1")
)

$ErrorActionPreference = "Continue"
$tempRoot = [System.IO.Path]::GetTempPath()
$fixture = Join-Path $tempRoot ("verify-phase1-symlink-test-" + [guid]::NewGuid().ToString("N"))
$project = Join-Path $fixture "project"
$outside = Join-Path $fixture "outside"
$evidence = Join-Path $fixture "evidence"

try {
    New-Item -ItemType Directory -Path (Join-Path $project "apps\mobile") -Force | Out-Null
    New-Item -ItemType Directory -Path $outside -Force | Out-Null
    "name: fixture" | Set-Content -LiteralPath (Join-Path $project "apps\mobile\pubspec.yaml") -Encoding UTF8
    $outsideFile = Join-Path $outside "secret.txt"
    "outside-content" | Set-Content -LiteralPath $outsideFile -Encoding UTF8
    $hash = (Get-FileHash -LiteralPath $outsideFile -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  link.txt" | Set-Content -LiteralPath (Join-Path $project "MANIFEST.sha256") -Encoding UTF8

    try {
        New-Item -ItemType SymbolicLink -Path (Join-Path $project "link.txt") `
            -Target $outsideFile -ErrorAction Stop | Out-Null
    } catch {
        Write-Host "NOT RUN: cannot create a symlink on this machine ($($_.Exception.Message))."
        Write-Host "Enable Developer Mode or run elevated, then re-run this test."
        exit 3
    }

    $shell = if (Get-Command pwsh -ErrorAction SilentlyContinue) { "pwsh" } else { "powershell" }
    & $shell -NoProfile -ExecutionPolicy Bypass -File $VerifyScript `
        -ProjectDir $project -OutputDir $evidence | Out-Host
    $verifyExit = $LASTEXITCODE

    $manifestLog = Join-Path $evidence "00-manifest-sha256.log"
    $logText = if (Test-Path -LiteralPath $manifestLog) {
        Get-Content -LiteralPath $manifestLog -Raw
    } else { "" }

    if ($verifyExit -eq 1 -and $logText -match "ESCAPES-ROOT") {
        Write-Host "PASS: symlink escaping the project root was rejected (exit $verifyExit)."
        exit 0
    }
    Write-Host "FAIL: expected exit 1 with ESCAPES-ROOT, got exit $verifyExit."
    Write-Host $logText
    exit 1
} finally {
    # Remove only this test's own fixture directory.
    if ($fixture.StartsWith($tempRoot) -and (Test-Path -LiteralPath $fixture)) {
        Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue
    }
}
