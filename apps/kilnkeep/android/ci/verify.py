"""Release gates for the exact files sent to the artifact."""
import os
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

def run(*args):
    return subprocess.check_output(args, text=True)

tests = Path(os.environ["APP_DIR"]) / "app/build/test-results/testDebugUnitTest"
suites = [ET.parse(f).getroot() for f in tests.glob("TEST-*.xml")]
assert any(s.get("name", "").endswith(".SubscriptionTest") for s in suites)
assert all(int(s.get(k, 0)) == 0 for s in suites for k in ("errors", "failures", "skipped"))
print("JVM tests passed:", sum(int(s.get("tests")) for s in suites))

tools = Path(os.environ["ANDROID_HOME"]) / "build-tools/36.0.0"
apk = Path("release/app-release.apk")
bundle = Path("release/app-release.aab")
cert = run("jarsigner", "-verify", "-verbose", "-certs", bundle)
assert "jar verified." in cert and "unsigned entries" not in cert and "CN=CoinNaut" in cert
assert "CN=CoinNaut" in run(tools / "apksigner", "verify", "--print-certs", apk)
print("Verified APK and AAB signatures: CN=CoinNaut")

package = os.environ["PACKAGE"]
version = os.environ["ANDROID_VERSION_CODE"]
badging = run(tools / "aapt2", "dump", "badging", apk)
print(badging.splitlines()[0])
assert f"package: name='{package}' " in badging and f"versionCode='{version}'" in badging
assert "compileSdkVersion='36'" in badging and "targetSdkVersion:'36'" in badging
analyzer = Path(os.environ["ANDROID_HOME"]) / "cmdline-tools/latest/bin/apkanalyzer"
assert run(analyzer, "manifest", "min-sdk", apk).strip() == "26"
permissions = run(tools / "aapt2", "dump", "permissions", apk)
assert "android.permission.INTERNET" not in permissions and "com.android.vending.BILLING" in permissions

# Read the packaged bundle manifest with the same SDK resource proto used by AGP.
cache = Path.home() / ".gradle/caches/modules-2/files-2.1"
proto = next((cache / "com.android.tools.build/aapt2-proto").glob("*/*/aapt2-proto-*.jar"))
protobuf = next((cache / "com.google.protobuf/protobuf-java").glob("*/*/protobuf-java-*.jar"))
run("java", "-cp", f"{proto}:{protobuf}", Path(__file__).with_name("CheckManifest.java"), bundle, package)
print("APK + AAB: package verified, minSdk=26, targetSdk=36, INTERNET absent")

for archive in (apk, bundle):
    count = 0
    with zipfile.ZipFile(archive) as z, tempfile.TemporaryDirectory() as tmp:
        for entry in z.infolist():
            if not entry.filename.endswith(".so"):
                continue
            lib = Path(tmp) / "lib.so"
            lib.write_bytes(z.read(entry))
            loads = [line.split() for line in run("readelf", "-lW", lib).splitlines()
                     if line.strip().startswith("LOAD ")]
            assert loads, entry.filename
            for load in loads:
                align = int(load[-1], 0)
                assert align >= 16384 and align & (align - 1) == 0, entry.filename
                assert (int(load[2], 0) - int(load[1], 0)) % 16384 == 0, entry.filename
            count += 1
    print(f"{archive}: {count} native libraries, 0 bad ELF files (16 KB)")
