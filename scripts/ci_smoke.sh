#!/usr/bin/env bash
# Install the actual signed APK and navigate the Flutter accessibility tree.
set -euo pipefail
PKG="${1:?package id required}"
adb install -r -g "${2:-app-release.apk}"
adb logcat -c
component=$(adb shell cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$PKG" | tr -d '\r' | tail -1)
[[ "$component" == "$PKG/"* ]]
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell am force-stop com.google.android.apps.nexuslauncher || true
adb shell am start -W -n "$component"
# Bind the crash gate to the process that actually launched. Unrelated
# Google APIs image services also write to the emulator crash buffer.
pid=$(adb shell pidof -s "$PKG" | tr -d '\r')
[[ "$pid" =~ ^[0-9]+$ ]]
sleep 30
mkdir -p smoke
trap 'adb logcat -d | tail -120 || true' ERR

python3 - "$PKG" <<'PY'
import re, subprocess, sys, time, xml.etree.ElementTree as ET
from pathlib import Path

package = sys.argv[1]
def adb(*args):
    return subprocess.check_output(['adb', *map(str,args)],timeout=35)

def window(label):
    path = '/data/local/tmp/smoke.xml'
    for attempt in range(8):
        adb('shell','pidof',package)
        try:
            adb('shell',f'rm -f {path} && uiautomator dump {path}')
            root = ET.fromstring(adb('exec-out','cat',path))
        except (ET.ParseError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
            time.sleep(2)
            continue
        windows = root.findall('node')
        if not windows or any(w.get('package') != package for w in windows):
            adb('shell','am','force-stop','com.google.android.apps.nexuslauncher')
            time.sleep(2)
            continue
        labels = []
        for node in root.iter('node'):
            text = ' '.join(node.get(key,'') for key in ('text','content-desc','tooltip')).strip()
            if text:
                labels.append(text)
            if label in text and node.get('package') == package:
                x,y,r,b = map(int,re.findall(r'\d+',node.get('bounds')))
                if r>x and b>y:
                    # Some Flutter versions merge the CTA into its parent card.
                    if label == 'Explore Pro' and '\n' in text and ' / year' in text:
                        return x+(r-x)//5, b-(b-y)//5
                    return (x+r)//2,(y+b)//2
        print('Waiting for', label, labels[:20])
        time.sleep(2)
    raise RuntimeError('Expected an unobstructed app window with '+label)

def shot(name):
    data = adb('exec-out','screencap','-p')
    assert data.startswith(b'\x89PNG\r\n\x1a\n') and len(data)>8000
    Path('smoke',name+'.png').write_bytes(data)
    print(name, len(data))

settings = window('Settings')
shot('01_main')
adb('shell','input','tap',*settings)
time.sleep(2)
explore = window('Explore Pro')
adb('shell','input','tap',*explore)
time.sleep(2)
window('Make room for the dates that matter.')
shot('02_pro')
w,h = map(int,re.findall(r'(\d+)x(\d+)',adb('shell','wm','size').decode())[-1])
adb('shell','input','swipe',w//2,h*4//5,w//2,h//5,350)
time.sleep(2)
window('Manage subscription')
window('Subscribe')
window('Google Play')
shot('03_subscription')
adb('shell','input','keyevent','KEYCODE_BACK')
time.sleep(2)
window('Explore Pro')
shot('04_settings')
assert len({p.read_bytes() for p in Path('smoke').glob('*.png')}) == 4
PY

if [[ "$(adb shell pidof -s "$PKG" | tr -d '\r')" != "$pid" ]]; then
  echo "::error::$PKG exited or restarted during smoke test"
  exit 1
fi
log=$(adb logcat -d --pid="$pid")
if grep -E 'FATAL EXCEPTION|Fatal signal [0-9]+|Unhandled Exception' <<< "$log"; then
  echo "::error::Crash in $PKG (pid $pid)"
  exit 1
fi
echo "Smoke test passed with $PKG in the foreground and four distinct screenshots."
