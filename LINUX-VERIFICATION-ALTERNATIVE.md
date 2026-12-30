# SHINZÆRIUM Phase 1 — Linux Verification Alternative

Status: **Phase 1 IN PROGRESS / NOT VERIFIED.** This procedure replaces the
Windows external-verifier path because no Windows computer or external
verifier is available. It does not lower the acceptance criteria; it
changes where each piece of evidence is produced.

Locked references (unchanged):

- Helper commit: `60ac6adedbfc4d1070ddc878117f46bf97601c29`
  (`Ganzvlty/shinzaerium-phase1-handoff`)
- Linux helper: `scripts/verify-phase1-linux.sh`, 26,400 bytes,
  SHA-256 `eca279fa936077a9d8af984d83e11a6032ee7ce7ed3d55ce8a63a9d4e353c9c8`
- Official package SHA-256:
  `67bf3a53a0c4cf3f35f9a82be03dbd53c64f8ba80edc70b6796bee19673453de`
- Application ID: `com.ganzvlty.shinzaerium`

## Feasibility in the Muse Linux environment

Checked 2026-12-31: x86_64, ~149 GB free disk, git/curl/tar/unzip/xz
present. Flutter, Dart, JDK, adb, and Android SDK are **not installed**.
They must be installed once, pinned, under `~/workspace/toolchain/` so
they survive VM replacement:

- Flutter 3.50.4 stable (Linux x64 archive, ~1.5 GB download)
- JDK 17 (Temurin or equivalent, ~190 MB)
- Android SDK command-line tools, then via sdkmanager: platform-tools,
  platforms;android-36, build-tools (version Flutter 3.50 requires),
  licenses accepted non-interactively with the owner's approval.

Risks: limited shared CPU/RAM (Gradle daemon may need a capped heap via
environment, without editing project configuration), long first-build
downloads (Gradle 9.5.0 distribution, pub dependencies), and VM
replacement interrupting a build. Mitigation: run the helper in the
background, keep evidence in fresh directories, never overwrite a
previous run's evidence.

## What Linux covers, what the phone covers

The Linux helper covers every build-side check: package hash, manifest
validation, Flutter 3.50.4 stable gate, JDK 17 / SDK API 36 /
platform-tools gate, `flutter pub get` (+ generated `pubspec.lock`),
`flutter analyze`, `flutter test`, `flutter build apk --debug`, APK
size + SHA-256.

It cannot cover device install/launch: there is no USB/adb path from
the VM to the owner's phone, so `--install-device` is not used and the
helper will record device-install/device-launch as NOT_RUN with
conclusion NOT VERIFIED (device evidence missing). That is expected and
honest, not a failure to hide.

Device evidence is produced manually on the owner's target device,
a Tecno Pova 5 Pro. Its Android version must be confirmed from the
device itself or by the owner, not assumed; the project minSdk is
API 24.

1. Owner receives the exact APK built by the helper run, identified by
   the size + SHA-256 in the evidence summary.
2. Owner installs it manually (allow install from the source app if
   Android asks) and launches it.
3. Owner returns: install result, launch result, a screenshot or photo
   of the running app showing the SHINZÆRIUM placeholder, device model
   and Android version, and any error dialog text verbatim.

## Procedure

1. Owner approves the one-time pinned toolchain installation above.
2. Download the Linux helper from the locked commit, verify its
   SHA-256, and run it in package mode against the official package
   with fresh extract/evidence directories.
3. Preserve the complete evidence directory and exit code exactly as
   produced, including a failed first run if one occurs.
4. Send the built APK to the owner with its size + SHA-256; collect the
   manual device evidence listed above.
5. Owner reviews build evidence + device evidence together. Only the
   owner may then mark Phase 1 VERIFIED/CLOSED; the helper alone will
   not, because its device steps are NOT_RUN in this path.

## Evidence checklist

- [ ] Helper file hash verified against the locked commit values.
- [ ] Complete helper evidence directory (summary.tsv, summary.txt,
      all logs, pubspec.lock.evidence) and helper exit code.
- [ ] Generated `pubspec.lock` from the extracted project.
- [ ] APK size + SHA-256 from evidence, matching the APK sent to the
      phone.
- [ ] Device install result and launch result, with screenshot/photo.
- [ ] Device model + Android version; any deviation or error verbatim.
- [ ] Statement that source package and project configuration were not
      changed.
