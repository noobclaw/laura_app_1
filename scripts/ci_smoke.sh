#!/usr/bin/env bash
# CI smoke test, called by .github/workflows/build-app.yml inside
# reactivecircus/android-emulator-runner. That action runs each script LINE as
# a separate `sh -c`, so state (variables, if-blocks) doesn't survive across
# lines — hence this file: one line in the workflow, full bash in here.
#
# Gates: the APK installs, launches, is still alive 30s later, and logged no
# FATAL EXCEPTION. Writes smoke-home.png as evidence for the artifact upload.
set -euo pipefail

PKG="${1:?usage: ci_smoke.sh <package-id> [apk-path]}"
APK="${2:-app-release.apk}"

echo "Smoke test: $PKG ($APK)"
adb install -r "$APK"
adb logcat -c || true
component=$(adb shell cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$PKG" | tr -d '\r' | tail -n 1)
[[ "$component" == "$PKG/"* ]]
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell am force-stop com.google.android.apps.nexuslauncher || true
adb shell am start -W -n "$component"
# Give Flutter time to reach the first frame (cold start on swiftshader).
sleep 30
# Evidence first, gates second — so a failure still leaves a screenshot and
# the crash log in the job output for diagnosis.
adb exec-out screencap -p > smoke-home.png
test -s smoke-home.png
# Gate 1: the process must still be alive.
if ! adb shell pidof "$PKG"; then
  echo "::error::App process died within 30s of launch"
  echo "=== crash-relevant logcat ==="
  adb logcat -d | grep -B 2 -A 30 -E "FATAL EXCEPTION|AndroidRuntime|Fatal signal" || true
  echo "=== last 120 logcat lines ==="
  adb logcat -d | tail -120 || true
  exit 1
fi
# Gate 2: no fatal Java/Kotlin crash in the log.
if adb logcat -d | grep "FATAL EXCEPTION" >/dev/null; then
  echo "::error::App crashed on launch"
  adb logcat -d | grep -B 2 -A 20 "FATAL EXCEPTION" || true
  exit 1
fi
# A live process alone does not prove the screenshot is of the app.
# A cold Pixel Launcher may leave its own ANR dialog above the activity.
app_visible() {
  local dump=/data/local/tmp/ci-window.xml
  adb shell "rm -f $dump && uiautomator dump $dump" >&2 || return 1
  adb exec-out cat "$dump" | python3 -c '
import sys
import xml.etree.ElementTree as ET
root = ET.parse(sys.stdin.buffer).getroot()
windows = root.findall("node")
visible = windows and all(node.get("package") == sys.argv[1] for node in windows)
sys.exit(0 if visible else 1)
' "$PKG"
}

for attempt in {1..5}; do
  if app_visible; then
    adb exec-out screencap -p > smoke-home.png
    test -s smoke-home.png
    echo "Smoke test passed with $PKG in the foreground."
    exit 0
  fi
  adb shell pidof "$PKG" >/dev/null || exit 1
  adb shell am force-stop com.google.android.apps.nexuslauncher || true
  sleep 3
done
echo "::error::Could not verify an unobstructed $PKG window"
exit 1
