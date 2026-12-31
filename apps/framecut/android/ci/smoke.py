"""Drive the release application through its accessibility tree."""
import os
import re
import subprocess
import time
import xml.etree.ElementTree as ET
from pathlib import Path

package = os.environ["PACKAGE"]
screens = Path("release/screenshots")

def adb(*args):
    return subprocess.check_output(["adb", *args], timeout=60)

def locate(label):
    root = ET.Element("empty")
    for _ in range(6):
        try:
            adb("shell", "uiautomator", "dump", "/sdcard/screen.xml")
            root = ET.fromstring(adb("exec-out", "cat", "/sdcard/screen.xml"))
        except (subprocess.SubprocessError, ET.ParseError):
            time.sleep(1)
            continue
        for node in root.iter("node"):
            if node.get("package") != package:
                continue
            if label in (node.get("text"), node.get("content-desc")):
                return map(int, re.findall(r"\d+", node.get("bounds")))
        time.sleep(1)
    raise RuntimeError(f"{label} missing: {[n.get('text') for n in root.iter('node') if n.get('text')]}")

def tap(label):
    x, y, right, bottom = locate(label)
    adb("shell", "input", "tap", str((x + right) // 2), str((y + bottom) // 2))

def capture(name, expected):
    time.sleep(2)
    locate(expected)
    png = adb("exec-out", "screencap", "-p")
    assert png.startswith(b"\x89PNG") and len(png) > 10000
    assert all(f.read_bytes() != png for f in screens.glob("*.png"))
    (screens / f"{name}.png").write_bytes(png)
    print(f"{name}: {expected}, {len(png)} bytes")

adb("install", "-r", "release/app-release.apk")
adb("logcat", "-c")
try:
    print(adb("shell", "am", "start", "-W", "-n", package + "/com.laura.framecut.MainActivity").decode())
    capture("01_main", "Stair Stringer")
    tap("Rafters")
    capture("02_tab2", "Roof Rafters")
    tap("Projects")
    capture("03_tab3", "Save a layout with the bookmark. Three projects are free.")
    tap("Stairs")
    time.sleep(2)
    tap("Settings")
    capture("04_settings", "Language")
    assert adb("shell", "pidof", package).strip()
finally:
    logs = adb("logcat", "-d").decode(errors="replace")
    if "FATAL EXCEPTION" in logs:
        print("\n".join(line for line in logs.splitlines() if "AndroidRuntime" in line))
        raise RuntimeError("FATAL EXCEPTION in logcat")
print("Smoke passed: 4 screens, 0 FATAL EXCEPTION")
