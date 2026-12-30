<#
.SYNOPSIS
  SHINZÆRIUM Phase 1 external Android build verification helper (Windows).

.DESCRIPTION
  Implements the procedure in "External Android Build Verification Guide v1.0".
  It never installs or upgrades a toolchain, never edits project
  configuration, and never deletes or overwrites user files: the output
  directory and the extraction directory must be new or empty.

  Note: `flutter pub get` and the first Gradle build download project
  dependencies / the pinned Gradle distribution, as described in the guide.
  That is dependency resolution, not toolchain installation.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\verify-phase1-windows.ps1 `
    -PackagePath C:\verify\shinzaerium-app-phase1-external-verification-2026-12-30.tar.gz `
    -ExtractDir C:\verify\extracted -OutputDir C:\verify\evidence

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\verify-phase1-windows.ps1 `
    -ProjectDir C:\verify\extracted\shinzaerium-app -OutputDir C:\verify\evidence
#>
[CmdletBinding()]
param(
    [string]$PackagePath = "",
    [string]$ExtractDir = "",
    [string]$ProjectDir = "",
    [Parameter(Mandatory = $true)]
    [string]$OutputDir,
    [switch]$InstallDevice,
    [string]$DeviceSerial = ""
)

$ErrorActionPreference = "Continue"
$OfficialPackageSha256 = "67bf3a53a0c4cf3f35f9a82be03dbd53c64f8ba80edc70b6796bee19673453de"
$ExpectedFlutterVersion = "3.50.4"
$ApplicationId = "com.ganzvlty.shinzaerium"

if ($PackagePath -and $ProjectDir) {
    Write-Error "Use either -PackagePath or -ProjectDir, not both."
    exit 2
}
if (-not $PackagePath -and -not $ProjectDir) {
    Write-Error "Either -PackagePath (with -ExtractDir) or -ProjectDir is required."
    exit 2
}
if ($PackagePath -and -not $ExtractDir) {
    Write-Error "-ExtractDir is required with -PackagePath."
    exit 2
}

function Ensure-NewOrEmptyDir {
    param([string]$Path, [string]$Label)
    if (Test-Path -LiteralPath $Path) {
        if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
            Write-Error "$Label exists and is not a directory: $Path"
            exit 2
        }
        if (Get-ChildItem -LiteralPath $Path -Force | Select-Object -First 1) {
            Write-Error "$Label is not empty; refusing to overwrite anything: $Path"
            exit 2
        }
    } else {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
    return (Resolve-Path -LiteralPath $Path).Path
}

$OutputDir = Ensure-NewOrEmptyDir -Path $OutputDir -Label "Output directory"
$SummaryTsv = Join-Path $OutputDir "summary.tsv"
"step`tstatus`texit_code`tlog_file`tnote" | Set-Content -LiteralPath $SummaryTsv -Encoding UTF8
$script:FailCount = 0
$script:DeviceInstallStatus = "NOT_RUN"
$script:DeviceLaunchStatus = "NOT_RUN"

function Record-Step {
    param([string]$Step, [string]$Status, [string]$ExitCode, [string]$LogFile, [string]$Note)
    $cleanNote = ($Note -replace "[`t`r`n]", " ")
    "$Step`t$Status`t$ExitCode`t$LogFile`t$cleanNote" |
        Add-Content -LiteralPath $SummaryTsv -Encoding UTF8
    Write-Host "[$Status] $Step (exit $ExitCode) $cleanNote"
    if ($Status -eq "FAIL") { $script:FailCount++ }
    if ($Step -eq "device-install") { $script:DeviceInstallStatus = $Status }
    if ($Step -eq "device-launch") { $script:DeviceLaunchStatus = $Status }
}

function Finish {
    # Build verification and Phase 1 closure are different things. VERIFIED
    # requires every required step to pass, including physical-device
    # installation and launch evidence. Passing build steps alone is
    # reported as such and never as VERIFIED. Phase 1 itself stays
    # IN PROGRESS until the owner reviews the evidence and closes it.
    if ($script:FailCount -gt 0) {
        $buildResult = "FAILED OR INCOMPLETE"
        $conclusion = "NOT VERIFIED"
    } elseif ($script:DeviceInstallStatus -eq "PASS" -and $script:DeviceLaunchStatus -eq "PASS") {
        $buildResult = "PASSED (including device install and launch)"
        $conclusion = "VERIFIED - READY FOR OWNER REVIEW"
    } else {
        $buildResult = "BUILD CHECKS PASSED - DEVICE EVIDENCE MISSING"
        $conclusion = "NOT VERIFIED (device install/launch evidence missing)"
    }
    $phase1Closure = "NOT CLOSED - Phase 1 remains IN PROGRESS until the owner reviews this evidence"
    $summary = @(
        "SHINZÆRIUM Phase 1 external verification summary"
        "Generated: $((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')) (UTC)"
        "Build verification: $buildResult"
        "Device install: $script:DeviceInstallStatus"
        "Device launch: $script:DeviceLaunchStatus"
        "Conclusion: $conclusion"
        "Phase 1 closure: $phase1Closure"
        ""
    ) + (Get-Content -LiteralPath $SummaryTsv)
    $summary | Set-Content -LiteralPath (Join-Path $OutputDir "summary.txt") -Encoding UTF8
    Write-Host "Build verification: $buildResult"
    Write-Host "Conclusion: $conclusion"
    Write-Host "Phase 1 closure: $phase1Closure"
    Write-Host "Evidence directory: $OutputDir"
    if ($script:FailCount -eq 0 -and $script:DeviceInstallStatus -eq "PASS" -and $script:DeviceLaunchStatus -eq "PASS") {
        exit 0
    } else {
        exit 1
    }
}

function Invoke-Logged {
    param(
        [string]$Step,
        [string]$LogName,
        [string]$WorkDir,
        [string]$FilePath,
        [string[]]$Arguments
    )
    $log = Join-Path $OutputDir $LogName
    @(
        "Step: $Step"
        "Command: $FilePath $($Arguments -join ' ')"
        "Working directory: $WorkDir"
        "Started (UTC): $((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))"
        "--- output ---"
    ) | Set-Content -LiteralPath $log -Encoding UTF8

    Push-Location -LiteralPath $WorkDir
    try {
        & $FilePath @Arguments 2>&1 |
            ForEach-Object { "$_" } |
            Tee-Object -FilePath $log -Append
        $code = $LASTEXITCODE
        if ($null -eq $code) { $code = 0 }
    } catch {
        $_ | Out-String | Add-Content -LiteralPath $log -Encoding UTF8
        $code = 1
    } finally {
        Pop-Location
    }

    @(
        "--- end output ---"
        "Exit code: $code"
        "Finished (UTC): $((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))"
    ) | Add-Content -LiteralPath $log -Encoding UTF8
    return $code
}

function Get-Sha256 {
    param([string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Resolve-ReparsePoints {
    # [System.IO.Path]::GetFullPath() only normalizes a path; it does not
    # resolve symlinks or other reparse points. Walk every existing path
    # component and substitute the target of any reparse point (symlink,
    # junction) so the caller can check where the path really leads.
    # Returns the fully resolved path, or $null when a reparse point cannot
    # be resolved (which the caller must treat as unsafe).
    param(
        [string]$Path,
        [int]$Depth = 0
    )
    if ($Depth -gt 40) { return $null }
    $full = [System.IO.Path]::GetFullPath($Path)
    $root = [System.IO.Path]::GetPathRoot($full)
    $rest = $full.Substring($root.Length)
    $parts = $rest -split '\\' | Where-Object { $_ -ne "" }
    $current = $root
    foreach ($part in $parts) {
        $current = Join-Path $current $part
        $item = Get-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue
        if (-not $item) { continue }
        if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            $target = $null
            if ($item.PSObject.Properties["Target"] -and $item.Target) {
                $target = @($item.Target)[0]
            } elseif ($item.PSObject.Properties["LinkTarget"] -and $item.LinkTarget) {
                $target = $item.LinkTarget
            }
            if (-not $target) { return $null }
            if (-not [System.IO.Path]::IsPathRooted($target)) {
                $parent = Split-Path -Parent $current
                $target = Join-Path $parent $target
            }
            $resolvedTarget = Resolve-ReparsePoints -Path $target -Depth ($Depth + 1)
            if (-not $resolvedTarget) { return $null }
            $current = $resolvedTarget
        }
    }
    return [System.IO.Path]::GetFullPath($current)
}

# ------------------------------------------------------------------ package
if ($PackagePath) {
    if (-not (Test-Path -LiteralPath $PackagePath -PathType Leaf)) {
        Record-Step "package-sha256" "FAIL" "2" "" "Package file not found: $PackagePath"
        Finish
    }
    $PackagePath = (Resolve-Path -LiteralPath $PackagePath).Path
    $actualSha = Get-Sha256 -Path $PackagePath
    @(
        "Package: $PackagePath"
        "Expected SHA-256: $OfficialPackageSha256 (official, no override)"
        "Actual SHA-256:   $actualSha"
    ) | Set-Content -LiteralPath (Join-Path $OutputDir "00-package-sha256.log") -Encoding UTF8

    if ($actualSha -ne $OfficialPackageSha256) {
        Record-Step "package-sha256" "FAIL" "1" "00-package-sha256.log" "Package SHA-256 mismatch; extraction not attempted."
        Finish
    }
    Record-Step "package-sha256" "PASS" "0" "00-package-sha256.log" "Package SHA-256 matches the guide."

    $ExtractDir = Ensure-NewOrEmptyDir -Path $ExtractDir -Label "Extraction directory"

    $tar = Get-Command tar.exe -ErrorAction SilentlyContinue
    if (-not $tar) {
        Record-Step "package-extract" "FAIL" "127" "" "tar.exe not found (included with Windows 10/11); nothing was installed automatically."
        Finish
    }

    $contentsLog = Join-Path $OutputDir "00-package-contents.log"
    & tar.exe -tzf $PackagePath 2>&1 |
        ForEach-Object { "$_" } |
        Set-Content -LiteralPath $contentsLog -Encoding UTF8
    $tarListCode = $LASTEXITCODE
    if ($null -eq $tarListCode) { $tarListCode = 0 }
    if ($tarListCode -ne 0) {
        Record-Step "package-extract" "FAIL" "$tarListCode" "00-package-contents.log" "Could not list package contents."
        Finish
    }
    $unsafe = Get-Content -LiteralPath $contentsLog |
        Where-Object { $_ -match '(^/|(^|/)\.\.(/|$)|^[A-Za-z]:)' }
    if ($unsafe) {
        Record-Step "package-extract" "FAIL" "1" "00-package-contents.log" "Package contains unsafe paths; extraction refused."
        Finish
    }

    $code = Invoke-Logged "package-extract" "00-package-extract.log" $ExtractDir `
        "tar.exe" @("-xzf", $PackagePath, "-C", $ExtractDir)
    if ($code -ne 0) {
        Record-Step "package-extract" "FAIL" "$code" "00-package-extract.log" "Extraction failed."
        Finish
    }
    Record-Step "package-extract" "PASS" "0" "00-package-extract.log" "Extracted into a new/empty directory."

    if (Test-Path -LiteralPath (Join-Path $ExtractDir "MANIFEST.sha256")) {
        $ProjectDir = $ExtractDir
    } else {
        $candidate = Get-ChildItem -LiteralPath $ExtractDir -Directory |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName "MANIFEST.sha256") } |
            Select-Object -First 1
        if ($candidate) { $ProjectDir = $candidate.FullName }
    }
    if (-not $ProjectDir) {
        Record-Step "manifest-sha256" "FAIL" "1" "" "MANIFEST.sha256 not found after extraction."
        Finish
    }
} else {
    Record-Step "package-sha256" "NOT_RUN" "" "" "Project-directory mode; no package supplied."
    Record-Step "package-extract" "NOT_RUN" "" "" "Project-directory mode; nothing extracted."
    if (-not (Test-Path -LiteralPath $ProjectDir -PathType Container)) {
        Record-Step "manifest-sha256" "FAIL" "2" "" "Project directory not found: $ProjectDir"
        Finish
    }
    $ProjectDir = (Resolve-Path -LiteralPath $ProjectDir).Path
}

# ----------------------------------------------------------------- manifest
$manifestPath = Join-Path $ProjectDir "MANIFEST.sha256"
$manifestLog = Join-Path $OutputDir "00-manifest-sha256.log"
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    Record-Step "manifest-sha256" "FAIL" "1" "" "MANIFEST.sha256 missing in $ProjectDir"
    Finish
}
@(
    "Project directory: $ProjectDir"
    "Manifest: $manifestPath"
) | Set-Content -LiteralPath $manifestLog -Encoding UTF8

$manifestOk = $true
$manifestCount = 0
$projectRootFull = [System.IO.Path]::GetFullPath($ProjectDir)
$projectRootResolved = Resolve-ReparsePoints -Path $ProjectDir
foreach ($line in Get-Content -LiteralPath $manifestPath) {
    if (-not $line.Trim()) { continue }
    $manifestCount++
    # Strict entry: exactly 64 hex chars, whitespace, optional '*', path.
    if ($line -notmatch '^([0-9a-fA-F]{64})\s+\*?(\S.*)$') {
        "INVALID-FORMAT $line" | Add-Content -LiteralPath $manifestLog -Encoding UTF8
        $manifestOk = $false
        continue
    }
    $expected = $Matches[1].ToLowerInvariant()
    $rel = $Matches[2].Trim() -replace '^\./', ''
    # Reject absolute paths (POSIX, drive-letter, UNC), backslash
    # separators, and any parent-traversal component, in either separator
    # style.
    $relSlash = $rel -replace '\\', '/'
    $segments = $relSlash -split '/'
    if (-not $rel -or $relSlash.StartsWith("/") -or $rel -match '^[A-Za-z]:' -or
        $rel.StartsWith("\\") -or $rel.Contains("\") -or ($segments -contains "..")) {
        "UNSAFE-PATH $rel" | Add-Content -LiteralPath $manifestLog -Encoding UTF8
        $manifestOk = $false
        continue
    }
    $full = [System.IO.Path]::GetFullPath((Join-Path $ProjectDir ($relSlash -replace '/', '\')))
    # Reject anything resolving outside the project root. GetFullPath only
    # normalizes, so also resolve symlink/reparse-point components and
    # check the real destination against the resolved project root.
    $resolved = Resolve-ReparsePoints -Path $full
    if (-not $full.StartsWith($projectRootFull.TrimEnd('\') + '\',
            [System.StringComparison]::OrdinalIgnoreCase) -or
        -not $resolved -or -not $projectRootResolved -or
        -not $resolved.StartsWith($projectRootResolved.TrimEnd('\') + '\',
            [System.StringComparison]::OrdinalIgnoreCase)) {
        "ESCAPES-ROOT $rel -> $(if ($resolved) { $resolved } else { '<unresolvable reparse point>' })" |
            Add-Content -LiteralPath $manifestLog -Encoding UTF8
        $manifestOk = $false
        continue
    }
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        "MISSING  $rel" | Add-Content -LiteralPath $manifestLog -Encoding UTF8
        $manifestOk = $false
        continue
    }
    $actual = Get-Sha256 -Path $full
    if ($actual -eq $expected) {
        "OK       $rel" | Add-Content -LiteralPath $manifestLog -Encoding UTF8
    } else {
        "MISMATCH $rel expected=$expected actual=$actual" |
            Add-Content -LiteralPath $manifestLog -Encoding UTF8
        $manifestOk = $false
    }
}
"Entries checked: $manifestCount" | Add-Content -LiteralPath $manifestLog -Encoding UTF8
if ($manifestCount -eq 0) {
    "EMPTY-MANIFEST no entries" | Add-Content -LiteralPath $manifestLog -Encoding UTF8
    Record-Step "manifest-sha256" "FAIL" "1" "00-manifest-sha256.log" "MANIFEST.sha256 is empty or contains zero entries; stopping before build steps."
    Finish
}
if (-not $manifestOk) {
    Record-Step "manifest-sha256" "FAIL" "1" "00-manifest-sha256.log" "Manifest verification failed; stopping before build steps."
    Finish
}
Record-Step "manifest-sha256" "PASS" "0" "00-manifest-sha256.log" "$manifestCount manifest entries verified."

$MobileDir = Join-Path $ProjectDir "apps\mobile"
if (-not (Test-Path -LiteralPath (Join-Path $MobileDir "pubspec.yaml"))) {
    Record-Step "project-layout" "FAIL" "1" "" "apps/mobile/pubspec.yaml not found under $ProjectDir"
    Finish
}

# ---------------------------------------------------------------- toolchain
$toolchainLog = Join-Path $OutputDir "00-toolchain.log"
$flutterCmd = Get-Command flutter -ErrorAction SilentlyContinue
$dartCmd = Get-Command dart -ErrorAction SilentlyContinue
$javaCmd = Get-Command java -ErrorAction SilentlyContinue
$adbCmd = Get-Command adb -ErrorAction SilentlyContinue
$sdkmanagerCmd = Get-Command sdkmanager -ErrorAction SilentlyContinue
$sdkRoot = $env:ANDROID_HOME
if (-not $sdkRoot) { $sdkRoot = $env:ANDROID_SDK_ROOT }

$toolchainLines = @(
    "Checked (UTC): $((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))"
    "Expected Flutter: $ExpectedFlutterVersion (stable)"
    "Expected JDK: 17"
    "Expected Android SDK: command-line tools + platform-tools + platform API 36"
    ""
    "flutter: $(if ($flutterCmd) { $flutterCmd.Source } else { 'NOT FOUND' })"
    "dart:    $(if ($dartCmd) { $dartCmd.Source } else { 'NOT FOUND (standalone; Flutter bundles its own Dart)' })"
    "java:    $(if ($javaCmd) { $javaCmd.Source } else { 'NOT FOUND (standalone; see flutter doctor -v for the JDK Flutter uses)' })"
    "adb:     $(if ($adbCmd) { $adbCmd.Source } else { 'NOT FOUND in PATH' })"
    "sdkmanager: $(if ($sdkmanagerCmd) { $sdkmanagerCmd.Source } else { 'NOT FOUND in PATH' })"
    "ANDROID_HOME/ANDROID_SDK_ROOT: $(if ($sdkRoot) { $sdkRoot } else { '<unset>' })"
)
if ($dartCmd) {
    $toolchainLines += "dart --version:"
    $toolchainLines += (& dart --version 2>&1 | ForEach-Object { "$_" })
}
if ($javaCmd) {
    $toolchainLines += "java -version:"
    $toolchainLines += (& java -version 2>&1 | ForEach-Object { "$_" })
}
if ($adbCmd) {
    $toolchainLines += "adb --version:"
    $toolchainLines += (& adb --version 2>&1 | Select-Object -First 2 | ForEach-Object { "$_" })
}
if ($sdkRoot) {
    if (Test-Path -LiteralPath (Join-Path $sdkRoot "platforms\android-36")) {
        $toolchainLines += "Android platform API 36: present ($sdkRoot\platforms\android-36)"
    } else {
        $toolchainLines += "Android platform API 36: NOT FOUND under $sdkRoot\platforms\"
    }
    if (Test-Path -LiteralPath (Join-Path $sdkRoot "platform-tools")) {
        $toolchainLines += "platform-tools: present"
    } else {
        $toolchainLines += "platform-tools: NOT FOUND under $sdkRoot"
    }
}
$toolchainLines | Set-Content -LiteralPath $toolchainLog -Encoding UTF8

if (-not $flutterCmd) {
    Record-Step "toolchain" "FAIL" "127" "00-toolchain.log" "Flutter not found in PATH; nothing was installed automatically."
    foreach ($step in @("flutter-version", "flutter-doctor", "flutter-pub-get",
                        "flutter-analyze", "flutter-test", "flutter-build-apk-debug")) {
        Record-Step $step "NOT_RUN" "" "" "Flutter unavailable."
    }
    Finish
}
Record-Step "toolchain" "PASS" "0" "00-toolchain.log" "Availability recorded; versions are proven by the steps below and doctor output."

# ----------------------------------------------------- verification steps
# 1. flutter --version
$code = Invoke-Logged "flutter-version" "01-flutter-version.log" $ProjectDir `
    "flutter" @("--version")
if ($code -ne 0) {
    Record-Step "flutter-version" "FAIL" "$code" "01-flutter-version.log" "flutter --version failed; stopping."
    foreach ($step in @("flutter-doctor", "flutter-pub-get", "flutter-analyze",
                        "flutter-test", "flutter-build-apk-debug")) {
        Record-Step $step "NOT_RUN" "" "" "Stopped after flutter --version failure."
    }
    Finish
}
$versionLog = Get-Content -LiteralPath (Join-Path $OutputDir "01-flutter-version.log") -Raw
$detectedFlutter = ""
if ($versionLog -match 'Flutter\s+([0-9]+\.[0-9]+\.[0-9]+)') {
    $detectedFlutter = $Matches[1]
}
$detectedChannel = "not-stable-or-unknown"
if ($versionLog -match '(?i)channel\s+stable|channel:\s*stable') {
    $detectedChannel = "stable"
}
if ($detectedFlutter -ne $ExpectedFlutterVersion -or $detectedChannel -ne "stable") {
    Record-Step "flutter-version" "FAIL" "$code" "01-flutter-version.log" "Detected Flutter $(if ($detectedFlutter) { $detectedFlutter } else { 'unknown' }) channel $detectedChannel, expected $ExpectedFlutterVersion stable; stopping so a different toolchain is not used silently."
    foreach ($step in @("flutter-doctor", "flutter-pub-get", "flutter-analyze",
                        "flutter-test", "flutter-build-apk-debug")) {
        Record-Step $step "NOT_RUN" "" "" "Stopped: Flutter version mismatch."
    }
    Finish
}
Record-Step "flutter-version" "PASS" "$code" "01-flutter-version.log" "Flutter $detectedFlutter stable detected."

# 2. flutter doctor -v (diagnostic: a non-zero exit is recorded and fails the
#    overall conclusion, but the remaining steps are still attempted because
#    doctor also reports non-Android issues; see the guide).
$code = Invoke-Logged "flutter-doctor" "02-flutter-doctor.log" $ProjectDir `
    "flutter" @("doctor", "-v")
if ($code -eq 0) {
    Record-Step "flutter-doctor" "PASS" "$code" "02-flutter-doctor.log" "Doctor completed; review the Android toolchain section in the log."
} else {
    Record-Step "flutter-doctor" "FAIL" "$code" "02-flutter-doctor.log" "Doctor reported issues; continuing to collect evidence, overall conclusion cannot be VERIFIED."
}

# Toolchain requirements gate: JDK 17 (the JDK Flutter/Gradle will use, as
# reported by doctor) and Android SDK platform API 36 + platform-tools are
# mandatory. Nothing is installed or upgraded here; a missing requirement
# is a recorded FAIL and stops the remaining steps.
$doctorLog = Get-Content -LiteralPath (Join-Path $OutputDir "02-flutter-doctor.log") -Raw
$javaMajor = ""
if ($doctorLog -match '(?im)Java version.*?(?:build|version)\s+(1\.\d+|\d+)') {
    $javaMajor = $Matches[1]
    if ($javaMajor -like "1.*") { $javaMajor = $javaMajor.Substring(2) }
}
$detectedSdkRoot = $sdkRoot
if (-not $detectedSdkRoot -and $doctorLog -match '(?im)Android SDK at\s+(.+?)\s*$') {
    $detectedSdkRoot = $Matches[1].Trim()
}
$platform36 = $detectedSdkRoot -and (Test-Path -LiteralPath (Join-Path $detectedSdkRoot "platforms\android-36"))
$platformTools = $detectedSdkRoot -and (Test-Path -LiteralPath (Join-Path $detectedSdkRoot "platform-tools"))
@(
    "Detected JDK major: $(if ($javaMajor) { $javaMajor } else { 'unknown' }) (required: 17)"
    "Android SDK root: $(if ($detectedSdkRoot) { $detectedSdkRoot } else { '<unknown>' })"
    "Platform API 36: $(if ($platform36) { 'present' } else { 'MISSING' })"
    "platform-tools: $(if ($platformTools) { 'present' } else { 'MISSING' })"
) | Set-Content -LiteralPath (Join-Path $OutputDir "02-toolchain-requirements.log") -Encoding UTF8
if ($javaMajor -ne "17" -or -not $platform36 -or -not $platformTools) {
    Record-Step "toolchain-requirements" "FAIL" "1" "02-toolchain-requirements.log" "Mandatory toolchain requirement unmet (JDK 17 / SDK platform API 36 / platform-tools); stopping. Nothing was installed automatically."
    foreach ($step in @("flutter-pub-get", "flutter-analyze", "flutter-test", "flutter-build-apk-debug")) {
        Record-Step $step "NOT_RUN" "" "" "Stopped: toolchain requirements unmet."
    }
    Finish
}
Record-Step "toolchain-requirements" "PASS" "0" "02-toolchain-requirements.log" "JDK 17, Android SDK platform API 36, and platform-tools verified."

# 3. flutter pub get
$code = Invoke-Logged "flutter-pub-get" "03-flutter-pub-get.log" $MobileDir `
    "flutter" @("pub", "get")
if ($code -ne 0) {
    Record-Step "flutter-pub-get" "FAIL" "$code" "03-flutter-pub-get.log" "pub get failed; analyze/test/build not attempted. No pubspec.lock was created by this script."
    Record-Step "pubspec-lock" "NOT_RUN" "" "" "pub get failed."
    foreach ($step in @("flutter-analyze", "flutter-test", "flutter-build-apk-debug")) {
        Record-Step $step "NOT_RUN" "" "" "Stopped after pub get failure."
    }
    Finish
}
Record-Step "flutter-pub-get" "PASS" "$code" "03-flutter-pub-get.log" "Dependencies resolved."

$lockPath = Join-Path $MobileDir "pubspec.lock"
if (Test-Path -LiteralPath $lockPath -PathType Leaf) {
    Copy-Item -LiteralPath $lockPath -Destination (Join-Path $OutputDir "pubspec.lock.evidence")
    $lockSha = Get-Sha256 -Path $lockPath
    $lockSize = (Get-Item -LiteralPath $lockPath).Length
    @(
        "pubspec.lock: $lockPath"
        "Size (bytes): $lockSize"
        "SHA-256: $lockSha"
        "Evidence copy: $(Join-Path $OutputDir 'pubspec.lock.evidence')"
        "Keep the generated lockfile with the repository; do not edit it manually."
    ) | Set-Content -LiteralPath (Join-Path $OutputDir "03-pubspec-lock.log") -Encoding UTF8
    Record-Step "pubspec-lock" "PASS" "0" "03-pubspec-lock.log" "Generated by pub get; $lockSize bytes; SHA-256 $lockSha"
} else {
    Record-Step "pubspec-lock" "FAIL" "1" "" "pub get succeeded but pubspec.lock is missing; stopping."
    foreach ($step in @("flutter-analyze", "flutter-test", "flutter-build-apk-debug")) {
        Record-Step $step "NOT_RUN" "" "" "Stopped: pubspec.lock missing after pub get."
    }
    Finish
}

# 4. flutter analyze (failure is recorded; test/build are still attempted so
#    the evidence set is complete, per the guide's stop rules).
$code = Invoke-Logged "flutter-analyze" "04-flutter-analyze.log" $MobileDir `
    "flutter" @("analyze")
if ($code -eq 0) {
    Record-Step "flutter-analyze" "PASS" "$code" "04-flutter-analyze.log" "No analyzer issues reported."
} else {
    Record-Step "flutter-analyze" "FAIL" "$code" "04-flutter-analyze.log" "Analyzer reported issues or failed; see log."
}

# 5. flutter test
$code = Invoke-Logged "flutter-test" "05-flutter-test.log" $MobileDir `
    "flutter" @("test")
if ($code -eq 0) {
    Record-Step "flutter-test" "PASS" "$code" "05-flutter-test.log" "Tests passed."
} else {
    Record-Step "flutter-test" "FAIL" "$code" "05-flutter-test.log" "Tests failed or could not run; see log."
}

# 6. flutter build apk --debug
$code = Invoke-Logged "flutter-build-apk-debug" "06-flutter-build-apk-debug.log" $MobileDir `
    "flutter" @("build", "apk", "--debug")
$apkPath = Join-Path $MobileDir "build\app\outputs\flutter-apk\app-debug.apk"
if ($code -ne 0) {
    Record-Step "flutter-build-apk-debug" "FAIL" "$code" "06-flutter-build-apk-debug.log" "Debug APK build failed; no APK evidence recorded."
    Record-Step "apk-evidence" "NOT_RUN" "" "" "Build failed."
    Finish
}
Record-Step "flutter-build-apk-debug" "PASS" "$code" "06-flutter-build-apk-debug.log" "Debug APK build completed."

if (-not (Test-Path -LiteralPath $apkPath -PathType Leaf)) {
    Record-Step "apk-evidence" "FAIL" "1" "" "Build reported success but APK not found at $apkPath"
    Finish
}
$apkSize = (Get-Item -LiteralPath $apkPath).Length
$apkSha = Get-Sha256 -Path $apkPath
@(
    "APK: $apkPath"
    "Size (bytes): $apkSize"
    "SHA-256: $apkSha"
) | Set-Content -LiteralPath (Join-Path $OutputDir "06-apk-evidence.log") -Encoding UTF8
Record-Step "apk-evidence" "PASS" "0" "06-apk-evidence.log" "$apkSize bytes; SHA-256 $apkSha"

# ------------------------------------------------------ optional device
if ($InstallDevice) {
    if (-not $adbCmd) {
        Record-Step "device-install" "FAIL" "127" "" "adb not found in PATH; installation not attempted."
        Record-Step "device-launch" "NOT_RUN" "" "" "adb unavailable."
        Finish
    }
    $adbArgs = @()
    if ($DeviceSerial) { $adbArgs = @("-s", $DeviceSerial) }

    $code = Invoke-Logged "device-install" "07-device-install.log" $ProjectDir `
        "adb" ($adbArgs + @("install", $apkPath))
    if ($code -ne 0) {
        Record-Step "device-install" "FAIL" "$code" "07-device-install.log" "adb install failed (no -r used, so an existing install is not overwritten); see log."
        Record-Step "device-launch" "NOT_RUN" "" "" "Installation failed."
        Finish
    }
    Record-Step "device-install" "PASS" "$code" "07-device-install.log" "Debug APK installed via adb."

    $code = Invoke-Logged "device-launch" "08-device-launch.log" $ProjectDir `
        "adb" ($adbArgs + @("shell", "am", "start", "-n", "$ApplicationId/.MainActivity"))
    $launchLog = Get-Content -LiteralPath (Join-Path $OutputDir "08-device-launch.log") -Raw
    if ($code -eq 0 -and $launchLog -notmatch '(?i)error|exception') {
        Record-Step "device-launch" "PASS" "$code" "08-device-launch.log" "Launch command accepted; confirm visually on the device and record it in the report."
    } else {
        Record-Step "device-launch" "FAIL" "$code" "08-device-launch.log" "Launch command failed or reported an error; see log."
    }
} else {
    Record-Step "device-install" "NOT_RUN" "" "" "Device installation not performed; VERIFIED cannot be claimed without it."
    Record-Step "device-launch" "NOT_RUN" "" "" "Device launch not performed; VERIFIED cannot be claimed without it."
    # Build checks may have passed, but without device evidence the
    # conclusion stays NOT VERIFIED and Phase 1 stays open.
}

Finish
