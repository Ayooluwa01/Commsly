#!/usr/bin/env bash
# Installs the release APK on the running emulator, launches it, and fails
# if the app crashes or hits an unhandled Dart error during startup.
#
# Catches release-only startup failures (e.g. R8 renaming code that a
# plugin looks up by name), which leave the app stuck on the splash.
set -uo pipefail

APK="$1"
PKG="com.ostevon.commsly"
WAIT_SECONDS=30
OUT="smoke-test"
mkdir -p "$OUT"

fail() {
  echo "::error::$1"
  adb logcat -d > "$OUT/logcat.txt" 2>/dev/null || true
  adb exec-out screencap -p > "$OUT/screen.png" 2>/dev/null || true
  exit 1
}

adb install -r "$APK" || fail "Could not install $APK"
adb logcat -c

adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null \
  || fail "Could not launch $PKG"

echo "Waiting ${WAIT_SECONDS}s for startup..."
sleep "$WAIT_SECONDS"

adb logcat -d > "$OUT/logcat.txt"
adb exec-out screencap -p > "$OUT/screen.png" || true

PID="$(adb shell pidof "$PKG" | tr -d '\r')"
[ -n "$PID" ] || fail "App is not running after ${WAIT_SECONDS}s (crashed?)"

# Native crashes, and Dart errors thrown during startup.
if grep -E "FATAL EXCEPTION|E flutter.*Unhandled Exception|NoSuchMethodError|ClassNotFoundException" \
    "$OUT/logcat.txt" | grep -E "$PKG|flutter|$PID" >"$OUT/errors.txt"; then
  cat "$OUT/errors.txt"
  fail "Startup errors found in logcat (see smoke-test artifact)"
fi

adb shell dumpsys activity activities | grep -q "ResumedActivity.*$PKG" \
  || fail "Commsly is not the foreground activity"

echo "Smoke test passed: app is running with no startup errors."
