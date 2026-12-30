# Phase 1 Verification Helper Scripts

These scripts help an external verifier run the procedure in
**SHINZÆRIUM — External Android Build Verification Guide v1.0** consistently
and keep the evidence. They do not install or upgrade any toolchain, do not
change project configuration, and refuse to write into a non-empty output or
extraction directory, so nothing is deleted or overwritten.

Prerequisites (installed by the verifier beforehand, per the guide):
Flutter 3.50.4 stable, JDK 17, Android SDK command-line tools +
platform-tools + platform API 36 with licenses accepted.

## Windows (PowerShell)

```powershell
powershell -ExecutionPolicy Bypass -File .\verify-phase1-windows.ps1 `
  -PackagePath C:\verify\shinzaerium-app-phase1-external-verification-2026-12-30.tar.gz `
  -ExtractDir C:\verify\extracted `
  -OutputDir C:\verify\evidence
```

Already-extracted project instead of a package:

```powershell
powershell -ExecutionPolicy Bypass -File .\verify-phase1-windows.ps1 `
  -ProjectDir C:\verify\extracted\shinzaerium-app `
  -OutputDir C:\verify\evidence
```

Optional device install/launch after a successful build:
add `-InstallDevice` (and `-DeviceSerial <serial>` if several devices are
connected).

## Linux (Bash)

```bash
chmod +x verify-phase1-linux.sh
./verify-phase1-linux.sh \
  --package /path/to/shinzaerium-app-phase1-external-verification-2026-12-30.tar.gz \
  --extract-dir /path/to/extracted \
  --output-dir /path/to/evidence
```

Already-extracted project instead of a package:

```bash
./verify-phase1-linux.sh \
  --project-dir /path/to/extracted/shinzaerium-app \
  --output-dir /path/to/evidence
```

Optional device install/launch after a successful build:
add `--install-device` (and `--device-serial <serial>` if needed).

## What the scripts do

1. Verify the package SHA-256 against the official value from the guide
   (`67bf3a53a0c4cf3f35f9a82be03dbd53c64f8ba80edc70b6796bee19673453de`)
   before extracting; a mismatch stops everything. There is no hash
   override option, so a different package can never be treated as the
   official one.
2. Extract into a new/empty directory (unsafe archive paths are refused),
   then verify every `MANIFEST.sha256` entry. An empty manifest, a
   malformed SHA-256, an absolute path, a `..` traversal, or a path
   resolving outside the project root is rejected. On Windows this
   includes paths that escape through a symlink or other reparse point
   (regression test: `tests/Test-ManifestSymlink.ps1`; it reports
   NOT RUN when symlink creation is not permitted on the machine).
3. Record Flutter/Dart/JDK/Android SDK availability, and enforce the
   mandatory toolchain gate after `flutter doctor -v`: Flutter 3.50.4
   **stable**, JDK 17, Android SDK platform API 36, and platform-tools.
   An unmet requirement is a recorded FAIL and stops the run; nothing is
   installed or upgraded automatically.
4. Run, in order: `flutter --version`, `flutter doctor -v`,
   `flutter pub get`, `flutter analyze`, `flutter test`,
   `flutter build apk --debug`. A Flutter version other than 3.50.4 stops
   the run so a different toolchain is never used silently. A failed
   `pub get` stops the remaining steps; other failures are recorded with
   their exit codes and the evidence collection continues where safe.
5. After a successful `pub get`, record the generated `pubspec.lock`
   (size + SHA-256) and copy it into the evidence folder as
   `pubspec.lock.evidence`. The lockfile itself stays in the project and
   must be kept with the repository; it is never created manually.
6. After a successful build, record the debug APK size in bytes and its
   SHA-256.

Each step writes its own log file in the output directory, plus
`summary.tsv` (step, status PASS/FAIL/NOT_RUN, exit code, log file, note)
and `summary.txt`. The summary separates the build-verification result from
Phase 1 closure:

- **VERIFIED** is reported only when every required step passed, including
  physical-device installation and launch. Without device evidence the
  conclusion stays **NOT VERIFIED (device install/launch evidence
  missing)**, even if all build checks passed, and `device-install` /
  `device-launch` are recorded as `NOT_RUN`.
- Phase 1 closure is always reported as **NOT CLOSED** by the scripts;
  Phase 1 remains IN PROGRESS until the owner reviews the evidence.
- Script exit code: `0` only for VERIFIED, `1` when not verified
  (including build-only success), `2` for usage/safety refusals.

Nothing is marked successful unless it actually ran.
