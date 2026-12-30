#!/usr/bin/env bash
# SHINZÆRIUM Phase 1 external Android build verification helper (Linux).
#
# Implements the procedure in "External Android Build Verification Guide v1.0".
# It never installs or upgrades a toolchain, never edits project
# configuration, and never deletes or overwrites user files: the output
# directory and the extraction directory must be new or empty.
#
# Note: `flutter pub get` and the first Gradle build download project
# dependencies / the pinned Gradle distribution, as described in the guide.
# That is dependency resolution, not toolchain installation.

set -u
set -o pipefail

OFFICIAL_PACKAGE_SHA256="67bf3a53a0c4cf3f35f9a82be03dbd53c64f8ba80edc70b6796bee19673453de"
EXPECTED_FLUTTER_VERSION="3.50.4"
APPLICATION_ID="com.ganzvlty.shinzaerium"

PACKAGE_PATH=""
EXTRACT_DIR=""
PROJECT_DIR=""
OUTPUT_DIR=""
INSTALL_DEVICE=0
DEVICE_SERIAL=""

usage() {
  cat <<'EOF'
Usage:
  verify-phase1-linux.sh --package <package.tar.gz> --extract-dir <new-or-empty-dir> --output-dir <new-or-empty-dir> [options]
  verify-phase1-linux.sh --project-dir <extracted-project-dir> --output-dir <new-or-empty-dir> [options]

Options:
  --package <path>          External verification package (.tar.gz). Its
                            SHA-256 must match the official value from the
                            guide; there is no override.
  --extract-dir <path>      Directory to extract into. Must be new or empty.
  --project-dir <path>      Already-extracted project root (contains
                            MANIFEST.sha256 and apps/mobile). In this mode the
                            package hash step is recorded as NOT_RUN.
  --output-dir <path>       Evidence/log directory. Must be new or empty.
  --install-device          After a successful build, install the debug APK
                            with adb (without -r) and launch it once.
  --device-serial <serial>  adb serial to use with --install-device.
  -h, --help                Show this help.

Exit codes: 0 = VERIFIED (all steps including device install/launch passed),
1 = not verified (including build-only success without device evidence),
2 = usage or safety refusal.
EOF
}

# Every value-taking option must be followed by a value that is present and
# is not another option. Without this check, `shift 2` on a lone option
# fails without consuming it and the parser would loop forever.
require_value() {
  # require_value <option> <remaining-arg-count> <next-arg-or-empty>
  if [ "$2" -lt 2 ] || [ -z "$3" ]; then
    echo "Option $1 requires a value." >&2
    usage >&2
    exit 2
  fi
  case "$3" in
    -*)
      echo "Option $1 requires a value, but the next argument looks like an option: $3" >&2
      usage >&2
      exit 2
      ;;
  esac
}

while [ $# -gt 0 ]; do
  case "$1" in
    --package) require_value "$1" "$#" "${2:-}"; PACKAGE_PATH="$2"; shift 2 ;;
    --extract-dir) require_value "$1" "$#" "${2:-}"; EXTRACT_DIR="$2"; shift 2 ;;
    --project-dir) require_value "$1" "$#" "${2:-}"; PROJECT_DIR="$2"; shift 2 ;;
    --output-dir) require_value "$1" "$#" "${2:-}"; OUTPUT_DIR="$2"; shift 2 ;;
    --install-device) INSTALL_DEVICE=1; shift ;;
    --device-serial) require_value "$1" "$#" "${2:-}"; DEVICE_SERIAL="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if [ -z "$OUTPUT_DIR" ]; then
  echo "--output-dir is required." >&2; exit 2
fi
if [ -n "$PACKAGE_PATH" ] && [ -n "$PROJECT_DIR" ]; then
  echo "Use either --package or --project-dir, not both." >&2; exit 2
fi
if [ -z "$PACKAGE_PATH" ] && [ -z "$PROJECT_DIR" ]; then
  echo "Either --package (with --extract-dir) or --project-dir is required." >&2; exit 2
fi
if [ -n "$PACKAGE_PATH" ] && [ -z "$EXTRACT_DIR" ]; then
  echo "--extract-dir is required with --package." >&2; exit 2
fi

# Refuse to write into a non-empty directory so nothing is overwritten.
ensure_new_or_empty_dir() {
  local dir="$1" label="$2"
  if [ -e "$dir" ] && [ ! -d "$dir" ]; then
    echo "$label exists and is not a directory: $dir" >&2; exit 2
  fi
  if [ -d "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ]; then
    echo "$label is not empty; refusing to overwrite anything: $dir" >&2; exit 2
  fi
  mkdir -p "$dir" || { echo "Cannot create $label: $dir" >&2; exit 2; }
}

ensure_new_or_empty_dir "$OUTPUT_DIR" "Output directory"
OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
SUMMARY_TSV="$OUTPUT_DIR/summary.tsv"
printf 'step\tstatus\texit_code\tlog_file\tnote\n' > "$SUMMARY_TSV"

FAIL_COUNT=0
DEVICE_INSTALL_STATUS="NOT_RUN"
DEVICE_LAUNCH_STATUS="NOT_RUN"

record() {
  # record <step> <status> <exit_code> <log_file> <note>
  local step="$1" status="$2" code="$3" log="$4" note="$5"
  note="$(printf '%s' "$note" | tr '\t\r\n' '   ')"
  printf '%s\t%s\t%s\t%s\t%s\n' "$step" "$status" "$code" "$log" "$note" >> "$SUMMARY_TSV"
  printf '[%s] %s (exit %s) %s\n' "$status" "$step" "$code" "$note"
  if [ "$status" = "FAIL" ]; then FAIL_COUNT=$((FAIL_COUNT + 1)); fi
  if [ "$step" = "device-install" ]; then DEVICE_INSTALL_STATUS="$status"; fi
  if [ "$step" = "device-launch" ]; then DEVICE_LAUNCH_STATUS="$status"; fi
}

finish() {
  # Build verification and Phase 1 closure are different things. VERIFIED
  # requires every required step to pass, including physical-device
  # installation and launch evidence. Passing build steps alone is reported
  # as such and never as VERIFIED. Phase 1 itself stays IN PROGRESS until
  # the owner reviews the evidence and closes it.
  local build_result phase1_closure conclusion
  if [ "$FAIL_COUNT" -gt 0 ]; then
    build_result="FAILED OR INCOMPLETE"
    conclusion="NOT VERIFIED"
  elif [ "$DEVICE_INSTALL_STATUS" = "PASS" ] && [ "$DEVICE_LAUNCH_STATUS" = "PASS" ]; then
    build_result="PASSED (including device install and launch)"
    conclusion="VERIFIED - READY FOR OWNER REVIEW"
  else
    build_result="BUILD CHECKS PASSED - DEVICE EVIDENCE MISSING"
    conclusion="NOT VERIFIED (device install/launch evidence missing)"
  fi
  phase1_closure="NOT CLOSED - Phase 1 remains IN PROGRESS until the owner reviews this evidence"
  {
    echo "SHINZÆRIUM Phase 1 external verification summary"
    echo "Generated: $(date -u '+%Y-%m-%dT%H:%M:%SZ') (UTC)"
    echo "Build verification: $build_result"
    echo "Device install: $DEVICE_INSTALL_STATUS"
    echo "Device launch: $DEVICE_LAUNCH_STATUS"
    echo "Conclusion: $conclusion"
    echo "Phase 1 closure: $phase1_closure"
    echo
    cat "$SUMMARY_TSV"
  } > "$OUTPUT_DIR/summary.txt"
  echo "Build verification: $build_result"
  echo "Conclusion: $conclusion"
  echo "Phase 1 closure: $phase1_closure"
  echo "Evidence directory: $OUTPUT_DIR"
  if [ "$FAIL_COUNT" -eq 0 ] && [ "$DEVICE_INSTALL_STATUS" = "PASS" ] && [ "$DEVICE_LAUNCH_STATUS" = "PASS" ]; then
    exit 0
  else
    exit 1
  fi
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    return 127
  fi
}

run_logged() {
  # run_logged <step> <log-name> <workdir> <command...>
  # Returns the command exit code; output is teed to the log file.
  local step="$1" log_name="$2" workdir="$3"; shift 3
  local log="$OUTPUT_DIR/$log_name"
  {
    echo "Step: $step"
    echo "Command: $*"
    echo "Working directory: $workdir"
    echo "Started (UTC): $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "--- output ---"
  } > "$log"
  ( cd "$workdir" && "$@" ) 2>&1 | tee -a "$log"
  local code="${PIPESTATUS[0]}"
  {
    echo "--- end output ---"
    echo "Exit code: $code"
    echo "Finished (UTC): $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  } >> "$log"
  return "$code"
}

# ---------------------------------------------------------------- package ---
if [ -n "$PACKAGE_PATH" ]; then
  if [ ! -f "$PACKAGE_PATH" ]; then
    record "package-sha256" "FAIL" "2" "" "Package file not found: $PACKAGE_PATH"
    finish
  fi
  PACKAGE_PATH="$(cd "$(dirname "$PACKAGE_PATH")" && pwd)/$(basename "$PACKAGE_PATH")"
  ACTUAL_SHA256="$(sha256_of "$PACKAGE_PATH")"
  HASH_CODE=$?
  {
    echo "Package: $PACKAGE_PATH"
    echo "Expected SHA-256: $OFFICIAL_PACKAGE_SHA256"
    echo "Actual SHA-256:   ${ACTUAL_SHA256:-<could not compute>}"
  } > "$OUTPUT_DIR/00-package-sha256.log"
  if [ "$HASH_CODE" -ne 0 ] || [ -z "$ACTUAL_SHA256" ]; then
    record "package-sha256" "FAIL" "$HASH_CODE" "00-package-sha256.log" "No SHA-256 tool available (sha256sum/shasum)."
    finish
  fi
  if [ "$(printf '%s' "$ACTUAL_SHA256" | tr 'A-F' 'a-f')" != "$(printf '%s' "$OFFICIAL_PACKAGE_SHA256" | tr 'A-F' 'a-f')" ]; then
    record "package-sha256" "FAIL" "1" "00-package-sha256.log" "Package SHA-256 mismatch; extraction not attempted."
    finish
  fi
  record "package-sha256" "PASS" "0" "00-package-sha256.log" "Package SHA-256 matches the guide."

  ensure_new_or_empty_dir "$EXTRACT_DIR" "Extraction directory"
  EXTRACT_DIR="$(cd "$EXTRACT_DIR" && pwd)"

  # Reject absolute or parent-traversing archive entries before extracting.
  if ! tar -tzf "$PACKAGE_PATH" > "$OUTPUT_DIR/00-package-contents.log" 2>&1; then
    record "package-extract" "FAIL" "1" "00-package-contents.log" "Could not list package contents."
    finish
  fi
  if grep -Eq '(^/|(^|/)\.\.(/|$))' "$OUTPUT_DIR/00-package-contents.log"; then
    record "package-extract" "FAIL" "1" "00-package-contents.log" "Package contains unsafe paths; extraction refused."
    finish
  fi
  run_logged "package-extract" "00-package-extract.log" "$EXTRACT_DIR" \
    tar -xzf "$PACKAGE_PATH" -C "$EXTRACT_DIR"
  EXTRACT_CODE=$?
  if [ "$EXTRACT_CODE" -ne 0 ]; then
    record "package-extract" "FAIL" "$EXTRACT_CODE" "00-package-extract.log" "Extraction failed."
    finish
  fi
  record "package-extract" "PASS" "0" "00-package-extract.log" "Extracted into a new/empty directory."

  # The package contains a single top-level project directory.
  if [ -f "$EXTRACT_DIR/MANIFEST.sha256" ]; then
    PROJECT_DIR="$EXTRACT_DIR"
  else
    for candidate in "$EXTRACT_DIR"/*/; do
      if [ -f "${candidate}MANIFEST.sha256" ]; then
        PROJECT_DIR="${candidate%/}"
        break
      fi
    done
  fi
  if [ -z "$PROJECT_DIR" ]; then
    record "manifest-sha256" "FAIL" "1" "" "MANIFEST.sha256 not found after extraction."
    finish
  fi
else
  record "package-sha256" "NOT_RUN" "" "" "Project-directory mode; no package supplied."
  record "package-extract" "NOT_RUN" "" "" "Project-directory mode; nothing extracted."
  if [ ! -d "$PROJECT_DIR" ]; then
    record "manifest-sha256" "FAIL" "2" "" "Project directory not found: $PROJECT_DIR"
    finish
  fi
  PROJECT_DIR="$(cd "$PROJECT_DIR" && pwd)"
fi

# ---------------------------------------------------------------- manifest --
MANIFEST_LOG="$OUTPUT_DIR/00-manifest-sha256.log"
if [ ! -f "$PROJECT_DIR/MANIFEST.sha256" ]; then
  record "manifest-sha256" "FAIL" "1" "" "MANIFEST.sha256 missing in $PROJECT_DIR"
  finish
fi
{
  echo "Project directory: $PROJECT_DIR"
  echo "Manifest: $PROJECT_DIR/MANIFEST.sha256"
} > "$MANIFEST_LOG"
MANIFEST_OK=1
MANIFEST_COUNT=0
PROJECT_REAL="$(cd "$PROJECT_DIR" && pwd -P)"
while IFS= read -r line || [ -n "$line" ]; do
  # Skip only truly blank lines; anything else must be a strict entry:
  # exactly 64 hex chars, whitespace, optional '*', then a relative path.
  case "$line" in
    "") continue ;;
  esac
  MANIFEST_COUNT=$((MANIFEST_COUNT + 1))
  if ! printf '%s' "$line" | grep -Eq '^[0-9a-fA-F]{64}[[:space:]]+\*?[^[:space:]]'; then
    echo "INVALID-FORMAT $line" >> "$MANIFEST_LOG"
    MANIFEST_OK=0
    continue
  fi
  expected="$(printf '%s' "$line" | awk '{print $1}')"
  rel="$(printf '%s' "$line" | sed -E 's/^[0-9a-fA-F]{64}[[:space:]]+\*?//')"
  rel="${rel#./}"
  # Reject absolute paths, Windows drive/UNC paths, backslash separators,
  # and any parent-traversal component.
  case "$rel" in
    ""|/*|\\*|[A-Za-z]:*|*\\*|..|../*|*/..|*/../*)
      echo "UNSAFE-PATH $rel" >> "$MANIFEST_LOG"
      MANIFEST_OK=0
      continue
      ;;
  esac
  # Reject anything that resolves outside the project root (including
  # through symlinks).
  target_real="$(readlink -f "$PROJECT_DIR/$rel" 2>/dev/null || printf '%s/%s' "$PROJECT_REAL" "$rel")"
  case "$target_real" in
    "$PROJECT_REAL"/*) ;;
    *)
      echo "ESCAPES-ROOT $rel -> $target_real" >> "$MANIFEST_LOG"
      MANIFEST_OK=0
      continue
      ;;
  esac
  if [ ! -f "$PROJECT_DIR/$rel" ]; then
    echo "MISSING  $rel" >> "$MANIFEST_LOG"
    MANIFEST_OK=0
    continue
  fi
  actual="$(sha256_of "$PROJECT_DIR/$rel")"
  if [ "$(printf '%s' "$actual" | tr 'A-F' 'a-f')" = "$(printf '%s' "$expected" | tr 'A-F' 'a-f')" ]; then
    echo "OK       $rel" >> "$MANIFEST_LOG"
  else
    echo "MISMATCH $rel expected=$expected actual=$actual" >> "$MANIFEST_LOG"
    MANIFEST_OK=0
  fi
done < "$PROJECT_DIR/MANIFEST.sha256"
echo "Entries checked: $MANIFEST_COUNT" >> "$MANIFEST_LOG"
if [ "$MANIFEST_COUNT" -eq 0 ]; then
  echo "EMPTY-MANIFEST no entries" >> "$MANIFEST_LOG"
  record "manifest-sha256" "FAIL" "1" "00-manifest-sha256.log" "MANIFEST.sha256 is empty or contains zero entries; stopping before build steps."
  finish
fi
if [ "$MANIFEST_OK" -ne 1 ]; then
  record "manifest-sha256" "FAIL" "1" "00-manifest-sha256.log" "Manifest verification failed; stopping before build steps."
  finish
fi
record "manifest-sha256" "PASS" "0" "00-manifest-sha256.log" "$MANIFEST_COUNT manifest entries verified."

MOBILE_DIR="$PROJECT_DIR/apps/mobile"
if [ ! -f "$MOBILE_DIR/pubspec.yaml" ]; then
  record "project-layout" "FAIL" "1" "" "apps/mobile/pubspec.yaml not found under $PROJECT_DIR"
  finish
fi

# --------------------------------------------------------------- toolchain --
TOOLCHAIN_LOG="$OUTPUT_DIR/00-toolchain.log"
{
  echo "Checked (UTC): $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  echo "Expected Flutter: $EXPECTED_FLUTTER_VERSION (stable)"
  echo "Expected JDK: 17"
  echo "Expected Android SDK: command-line tools + platform-tools + platform API 36"
  echo
} > "$TOOLCHAIN_LOG"

FLUTTER_BIN="$(command -v flutter || true)"
DART_BIN="$(command -v dart || true)"
JAVA_BIN="$(command -v java || true)"
ADB_BIN="$(command -v adb || true)"
SDKMANAGER_BIN="$(command -v sdkmanager || true)"
SDK_ROOT="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"

{
  echo "flutter: ${FLUTTER_BIN:-NOT FOUND}"
  echo "dart:    ${DART_BIN:-NOT FOUND (standalone; Flutter bundles its own Dart)}"
  echo "java:    ${JAVA_BIN:-NOT FOUND (standalone; see flutter doctor -v for the JDK Flutter uses)}"
  echo "adb:     ${ADB_BIN:-NOT FOUND in PATH}"
  echo "sdkmanager: ${SDKMANAGER_BIN:-NOT FOUND in PATH}"
  echo "ANDROID_HOME/ANDROID_SDK_ROOT: ${SDK_ROOT:-<unset>}"
  if [ -n "$DART_BIN" ]; then echo "dart --version:"; dart --version 2>&1; fi
  if [ -n "$JAVA_BIN" ]; then echo "java -version:"; java -version 2>&1; fi
  if [ -n "$ADB_BIN" ]; then echo "adb --version:"; adb --version 2>&1 | head -n 2; fi
  if [ -n "$SDK_ROOT" ]; then
    if [ -d "$SDK_ROOT/platforms/android-36" ]; then
      echo "Android platform API 36: present ($SDK_ROOT/platforms/android-36)"
    else
      echo "Android platform API 36: NOT FOUND under $SDK_ROOT/platforms/"
    fi
    if [ -d "$SDK_ROOT/platform-tools" ]; then
      echo "platform-tools: present"
    else
      echo "platform-tools: NOT FOUND under $SDK_ROOT"
    fi
  fi
} >> "$TOOLCHAIN_LOG" 2>&1

if [ -z "$FLUTTER_BIN" ]; then
  record "toolchain" "FAIL" "127" "00-toolchain.log" "Flutter not found in PATH; nothing was installed automatically."
  record "flutter-version" "NOT_RUN" "" "" "Flutter unavailable."
  record "flutter-doctor" "NOT_RUN" "" "" "Flutter unavailable."
  record "flutter-pub-get" "NOT_RUN" "" "" "Flutter unavailable."
  record "flutter-analyze" "NOT_RUN" "" "" "Flutter unavailable."
  record "flutter-test" "NOT_RUN" "" "" "Flutter unavailable."
  record "flutter-build-apk-debug" "NOT_RUN" "" "" "Flutter unavailable."
  finish
fi
record "toolchain" "PASS" "0" "00-toolchain.log" "Availability recorded; versions are proven by the steps below and doctor output."

# ------------------------------------------------------ verification steps --
# 1. flutter --version
run_logged "flutter-version" "01-flutter-version.log" "$PROJECT_DIR" flutter --version
CODE=$?
if [ "$CODE" -ne 0 ]; then
  record "flutter-version" "FAIL" "$CODE" "01-flutter-version.log" "flutter --version failed; stopping."
  record "flutter-doctor" "NOT_RUN" "" "" "Stopped after flutter --version failure."
  record "flutter-pub-get" "NOT_RUN" "" "" "Stopped after flutter --version failure."
  record "flutter-analyze" "NOT_RUN" "" "" "Stopped after flutter --version failure."
  record "flutter-test" "NOT_RUN" "" "" "Stopped after flutter --version failure."
  record "flutter-build-apk-debug" "NOT_RUN" "" "" "Stopped after flutter --version failure."
  finish
fi
DETECTED_FLUTTER="$(grep -Eo 'Flutter [0-9]+\.[0-9]+\.[0-9]+' "$OUTPUT_DIR/01-flutter-version.log" | head -n 1 | awk '{print $2}')"
if grep -Eqi 'channel[[:space:]]+stable|channel:[[:space:]]*stable' "$OUTPUT_DIR/01-flutter-version.log"; then
  DETECTED_CHANNEL="stable"
else
  DETECTED_CHANNEL="not-stable-or-unknown"
fi
if [ "$DETECTED_FLUTTER" != "$EXPECTED_FLUTTER_VERSION" ] || [ "$DETECTED_CHANNEL" != "stable" ]; then
  record "flutter-version" "FAIL" "$CODE" "01-flutter-version.log" "Detected Flutter ${DETECTED_FLUTTER:-unknown} channel $DETECTED_CHANNEL, expected $EXPECTED_FLUTTER_VERSION stable; stopping so a different toolchain is not used silently."
  record "flutter-doctor" "NOT_RUN" "" "" "Stopped: Flutter version mismatch."
  record "flutter-pub-get" "NOT_RUN" "" "" "Stopped: Flutter version mismatch."
  record "flutter-analyze" "NOT_RUN" "" "" "Stopped: Flutter version mismatch."
  record "flutter-test" "NOT_RUN" "" "" "Stopped: Flutter version mismatch."
  record "flutter-build-apk-debug" "NOT_RUN" "" "" "Stopped: Flutter version mismatch."
  finish
fi
record "flutter-version" "PASS" "$CODE" "01-flutter-version.log" "Flutter $DETECTED_FLUTTER stable detected."

# 2. flutter doctor -v (diagnostic: a non-zero exit is recorded and fails the
#    overall conclusion, but the remaining steps are still attempted because
#    doctor also reports non-Android issues; see the guide).
run_logged "flutter-doctor" "02-flutter-doctor.log" "$PROJECT_DIR" flutter doctor -v
CODE=$?
if [ "$CODE" -eq 0 ]; then
  record "flutter-doctor" "PASS" "$CODE" "02-flutter-doctor.log" "Doctor completed; review the Android toolchain section in the log."
else
  record "flutter-doctor" "FAIL" "$CODE" "02-flutter-doctor.log" "Doctor reported issues; continuing to collect evidence, overall conclusion cannot be VERIFIED."
fi

# Toolchain requirements gate: JDK 17 (the JDK Flutter/Gradle will use, as
# reported by doctor) and Android SDK platform API 36 + platform-tools are
# mandatory. Nothing is installed or upgraded here; a missing requirement is
# a recorded FAIL and stops the remaining steps.
DOCTOR_LOG="$OUTPUT_DIR/02-flutter-doctor.log"
GATE_LOG="$OUTPUT_DIR/02-toolchain-requirements.log"
JAVA_LINE="$(grep -i 'Java version' "$DOCTOR_LOG" | head -n 1 || true)"
JAVA_MAJOR="$(printf '%s' "$JAVA_LINE" | grep -Eo '(build|version)[[:space:]]+1\.[0-9]+|(build|version)[[:space:]]+[0-9]+' | head -n 1 | awk '{print $2}')"
case "$JAVA_MAJOR" in
  1.*) JAVA_MAJOR="${JAVA_MAJOR#1.}" ;;
  *.*) JAVA_MAJOR="${JAVA_MAJOR%%.*}" ;;
esac
DETECTED_SDK_ROOT="$SDK_ROOT"
if [ -z "$DETECTED_SDK_ROOT" ]; then
  DETECTED_SDK_ROOT="$(grep -i 'Android SDK at' "$DOCTOR_LOG" | head -n 1 | sed -E 's/.*Android SDK at[[:space:]]+//' | tr -d '\r' || true)"
fi
{
  echo "Doctor Java line: ${JAVA_LINE:-<not found>}"
  echo "Detected JDK major: ${JAVA_MAJOR:-unknown} (required: 17)"
  echo "Android SDK root: ${DETECTED_SDK_ROOT:-<unknown>}"
  if [ -n "$DETECTED_SDK_ROOT" ] && [ -d "$DETECTED_SDK_ROOT/platforms/android-36" ]; then
    echo "Platform API 36: present"
  else
    echo "Platform API 36: MISSING"
  fi
  if [ -n "$DETECTED_SDK_ROOT" ] && [ -d "$DETECTED_SDK_ROOT/platform-tools" ]; then
    echo "platform-tools: present"
  else
    echo "platform-tools: MISSING"
  fi
} > "$GATE_LOG"
GATE_OK=1
[ "$JAVA_MAJOR" = "17" ] || GATE_OK=0
[ -n "$DETECTED_SDK_ROOT" ] && [ -d "$DETECTED_SDK_ROOT/platforms/android-36" ] || GATE_OK=0
[ -n "$DETECTED_SDK_ROOT" ] && [ -d "$DETECTED_SDK_ROOT/platform-tools" ] || GATE_OK=0
if [ "$GATE_OK" -ne 1 ]; then
  record "toolchain-requirements" "FAIL" "1" "02-toolchain-requirements.log" "Mandatory toolchain requirement unmet (JDK 17 / SDK platform API 36 / platform-tools); stopping. Nothing was installed automatically."
  record "flutter-pub-get" "NOT_RUN" "" "" "Stopped: toolchain requirements unmet."
  record "flutter-analyze" "NOT_RUN" "" "" "Stopped: toolchain requirements unmet."
  record "flutter-test" "NOT_RUN" "" "" "Stopped: toolchain requirements unmet."
  record "flutter-build-apk-debug" "NOT_RUN" "" "" "Stopped: toolchain requirements unmet."
  finish
fi
record "toolchain-requirements" "PASS" "0" "02-toolchain-requirements.log" "JDK 17, Android SDK platform API 36, and platform-tools verified."

# 3. flutter pub get
run_logged "flutter-pub-get" "03-flutter-pub-get.log" "$MOBILE_DIR" flutter pub get
CODE=$?
if [ "$CODE" -ne 0 ]; then
  record "flutter-pub-get" "FAIL" "$CODE" "03-flutter-pub-get.log" "pub get failed; analyze/test/build not attempted. No pubspec.lock was created by this script."
  record "pubspec-lock" "NOT_RUN" "" "" "pub get failed."
  record "flutter-analyze" "NOT_RUN" "" "" "Stopped after pub get failure."
  record "flutter-test" "NOT_RUN" "" "" "Stopped after pub get failure."
  record "flutter-build-apk-debug" "NOT_RUN" "" "" "Stopped after pub get failure."
  finish
fi
record "flutter-pub-get" "PASS" "$CODE" "03-flutter-pub-get.log" "Dependencies resolved."

if [ -f "$MOBILE_DIR/pubspec.lock" ]; then
  cp "$MOBILE_DIR/pubspec.lock" "$OUTPUT_DIR/pubspec.lock.evidence"
  LOCK_SHA="$(sha256_of "$MOBILE_DIR/pubspec.lock")"
  LOCK_SIZE="$(wc -c < "$MOBILE_DIR/pubspec.lock" | tr -d ' ')"
  {
    echo "pubspec.lock: $MOBILE_DIR/pubspec.lock"
    echo "Size (bytes): $LOCK_SIZE"
    echo "SHA-256: $LOCK_SHA"
    echo "Evidence copy: $OUTPUT_DIR/pubspec.lock.evidence"
    echo "Keep the generated lockfile with the repository; do not edit it manually."
  } > "$OUTPUT_DIR/03-pubspec-lock.log"
  record "pubspec-lock" "PASS" "0" "03-pubspec-lock.log" "Generated by pub get; $LOCK_SIZE bytes; SHA-256 $LOCK_SHA"
else
  record "pubspec-lock" "FAIL" "1" "" "pub get succeeded but pubspec.lock is missing; stopping."
  record "flutter-analyze" "NOT_RUN" "" "" "Stopped: pubspec.lock missing after pub get."
  record "flutter-test" "NOT_RUN" "" "" "Stopped: pubspec.lock missing after pub get."
  record "flutter-build-apk-debug" "NOT_RUN" "" "" "Stopped: pubspec.lock missing after pub get."
  finish
fi

# 4. flutter analyze (failure is recorded; test/build are still attempted so
#    the evidence set is complete, per the guide's stop rules).
run_logged "flutter-analyze" "04-flutter-analyze.log" "$MOBILE_DIR" flutter analyze
CODE=$?
if [ "$CODE" -eq 0 ]; then
  record "flutter-analyze" "PASS" "$CODE" "04-flutter-analyze.log" "No analyzer issues reported."
else
  record "flutter-analyze" "FAIL" "$CODE" "04-flutter-analyze.log" "Analyzer reported issues or failed; see log."
fi

# 5. flutter test
run_logged "flutter-test" "05-flutter-test.log" "$MOBILE_DIR" flutter test
CODE=$?
if [ "$CODE" -eq 0 ]; then
  record "flutter-test" "PASS" "$CODE" "05-flutter-test.log" "Tests passed."
else
  record "flutter-test" "FAIL" "$CODE" "05-flutter-test.log" "Tests failed or could not run; see log."
fi

# 6. flutter build apk --debug
run_logged "flutter-build-apk-debug" "06-flutter-build-apk-debug.log" "$MOBILE_DIR" flutter build apk --debug
CODE=$?
APK_PATH="$MOBILE_DIR/build/app/outputs/flutter-apk/app-debug.apk"
if [ "$CODE" -ne 0 ]; then
  record "flutter-build-apk-debug" "FAIL" "$CODE" "06-flutter-build-apk-debug.log" "Debug APK build failed; no APK evidence recorded."
  record "apk-evidence" "NOT_RUN" "" "" "Build failed."
  finish
fi
record "flutter-build-apk-debug" "PASS" "$CODE" "06-flutter-build-apk-debug.log" "Debug APK build completed."

if [ ! -f "$APK_PATH" ]; then
  record "apk-evidence" "FAIL" "1" "" "Build reported success but APK not found at $APK_PATH"
  finish
fi
APK_SIZE="$(wc -c < "$APK_PATH" | tr -d ' ')"
APK_SHA="$(sha256_of "$APK_PATH")"
{
  echo "APK: $APK_PATH"
  echo "Size (bytes): $APK_SIZE"
  echo "SHA-256: $APK_SHA"
} > "$OUTPUT_DIR/06-apk-evidence.log"
record "apk-evidence" "PASS" "0" "06-apk-evidence.log" "$APK_SIZE bytes; SHA-256 $APK_SHA"

# ------------------------------------------------------- optional device ---
if [ "$INSTALL_DEVICE" -eq 1 ]; then
  if [ -z "$ADB_BIN" ]; then
    record "device-install" "FAIL" "127" "" "adb not found in PATH; installation not attempted."
    record "device-launch" "NOT_RUN" "" "" "adb unavailable."
    finish
  fi
  ADB_ARGS=()
  if [ -n "$DEVICE_SERIAL" ]; then ADB_ARGS=(-s "$DEVICE_SERIAL"); fi

  run_logged "device-install" "07-device-install.log" "$PROJECT_DIR" \
    adb "${ADB_ARGS[@]}" install "$APK_PATH"
  CODE=$?
  if [ "$CODE" -ne 0 ]; then
    record "device-install" "FAIL" "$CODE" "07-device-install.log" "adb install failed (no -r used, so an existing install is not overwritten); see log."
    record "device-launch" "NOT_RUN" "" "" "Installation failed."
    finish
  fi
  record "device-install" "PASS" "$CODE" "07-device-install.log" "Debug APK installed via adb."

  run_logged "device-launch" "08-device-launch.log" "$PROJECT_DIR" \
    adb "${ADB_ARGS[@]}" shell am start -n "$APPLICATION_ID/.MainActivity"
  CODE=$?
  if [ "$CODE" -eq 0 ] && ! grep -qiE 'error|exception' "$OUTPUT_DIR/08-device-launch.log"; then
    record "device-launch" "PASS" "$CODE" "08-device-launch.log" "Launch command accepted; confirm visually on the device and record it in the report."
  else
    record "device-launch" "FAIL" "$CODE" "08-device-launch.log" "Launch command failed or reported an error; see log."
  fi
else
  record "device-install" "NOT_RUN" "" "" "Device installation not performed; VERIFIED cannot be claimed without it."
  record "device-launch" "NOT_RUN" "" "" "Device launch not performed; VERIFIED cannot be claimed without it."
  # Build checks may have passed, but without device evidence the
  # conclusion stays NOT VERIFIED and Phase 1 stays open.
fi

finish
