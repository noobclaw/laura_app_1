#!/usr/bin/env bash
# CI smoke test, called by .github/workflows/build-app.yml inside
# reactivecircus/android-emulator-runner. That action runs each script LINE as
# a separate `sh -c`, so state (variables, if-blocks) doesn't survive across
# lines — hence this file: one line in the workflow, full bash in here.
#
# Gates: the APK installs, launches, is still alive 30s later, and logged no
# FATAL EXCEPTION. Capture four distinct app screens.
set -Eeuo pipefail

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
adb shell wm size 1080x1920
adb shell wm density 480
adb shell am start -W -n "$component"
# Give Flutter time to reach the first frame (cold start on swiftshader).
sleep 30
mkdir -p screenshots
diagnose() {
  adb logcat -d | grep -B 2 -A 20 -E 'FATAL EXCEPTION|AndroidRuntime|Fatal signal|Unhandled Exception' || true
  adb shell dumpsys window | grep mCurrentFocus || true
  cat window.xml || true
  adb exec-out screencap -p > screenshots/diagnostic.png || true
}
trap diagnose ERR

# Match Flutter semantics, including merged labels. Never tap Subscribe.
locate() {
  local label="$1"
  for attempt in {1..5}; do
    adb shell pidof "$PKG" >/dev/null || return 1
    if adb shell 'rm -f /data/local/tmp/window.xml && uiautomator dump /data/local/tmp/window.xml' >&2 &&
       adb exec-out cat /data/local/tmp/window.xml > window.xml &&
       python3 - "$PKG" "$label" <<'PYUI'
import re, sys, xml.etree.ElementTree as ET
pkg, label = sys.argv[1:]
root = ET.parse('window.xml').getroot()
windows = root.findall('node')
if not windows or any(w.get('package') != pkg for w in windows):
    sys.exit(1)
nodes = list(root.iter('node'))
for n in nodes:
    text = '\n'.join(n.get(k, '') for k in ('text', 'content-desc', 'tooltip-text'))
    if label and label not in text.splitlines() and label not in text:
        continue
    x, y, r, b = map(int, re.findall(r'-?\d+', n.get('bounds')))
    if 0 <= x < r <= 1080 and 0 <= y < b <= 1920:
        print((x+r)//2, (y+b)//2)
        sys.exit(0)
sys.exit(1)
PYUI
    then return 0; fi
    adb shell am force-stop com.google.android.apps.nexuslauncher || true
    sleep 2
  done
  return 1
}

tap() {
  local point x y
  # Some Android builds omit icon tooltips from accessibility dumps.
  # Only the home toolbar has a coordinate fallback at our fixed density.
  if ! point=$(locate "$1"); then
    locate '' >/dev/null || return 1
    case "$PKG/$1" in
      com.coinnaut.remcard/More) point="978 174" ;;
      com.coinnaut.goldenscout/Settings) point="936 216" ;;
      com.coinnaut.orbit/Settings|com.coinnaut.picbox/Settings) point="984 162" ;;
      *) return 1 ;;
    esac
  fi
  read -r x y <<< "$point"
  adb shell input tap "$x" "$y"
  sleep 3
}

capture() {
  local file="screenshots/$1.png"
  locate "$2" >/dev/null
  adb exec-out screencap -p > "$file"
  test -s "$file"
  echo "Captured $file"
}

capture 01_main ''
if [[ "$PKG" == com.coinnaut.remcard ]]; then
  tap More
fi
tap Settings
capture 04_settings 'Explore Pro'
# The accessibility node can span the entire row. Tap the visible
# left-aligned link on the fixed 1080 x 1920, 480 dpi device instead.
# Confirm the unique benefit heading, since both screens say Pro.
heading='More targets for your observing'
adb shell input tap 250 733
sleep 3
if ! locate "$heading" >/dev/null; then
  locate 'Explore Pro' >/dev/null
  # On a different font layout, follow the text's vertical center.
  read -r x y <<< "$(locate 'Explore Pro')"
  echo "Retrying Explore Pro at the link baseline (node center $x $y)"
  adb shell input tap 250 "$y"
  sleep 3
fi
capture 02_pro "$heading"
adb shell input swipe 530 1500 530 280 400
sleep 2
adb shell input swipe 530 1500 530 280 400
sleep 3
if ! locate 'Manage subscription' >/dev/null; then
  adb shell input swipe 540 1420 540 360 700
  sleep 3
fi
capture 03_subscription 'Manage subscription'
grep -Fq 'Google Play' window.xml
grep -Fq '/ year' window.xml
if grep -E 'App Store|One-time purchase|No subscription|Apple' window.xml; then
  echo "::error::Unexpected Apple purchase copy"
  exit 1
fi
[[ $(sha256sum screenshots/*.png | cut -d ' ' -f1 | sort -u | wc -l) -eq 4 ]]
adb shell pidof "$PKG"
if adb logcat -d | grep -E 'FATAL EXCEPTION|Fatal signal|Unhandled Exception' >/dev/null; then
  diagnose
  exit 1
fi
echo "Smoke test passed with $PKG in the foreground."
