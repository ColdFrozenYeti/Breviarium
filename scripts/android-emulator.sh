#!/usr/bin/env bash
# Build tooling only. On a running emulator (android.yml): the tests, then the test app
# itself, opened and captured. Writes the measurements and the picture to $1.
set -euo pipefail
out="$PWD/$1"
mkdir -p "$out"
cd "$(dirname "$0")/../Android"

echo "Memory limits for an app: $(adb shell getprop dalvik.vm.heapgrowthlimit | tr -d '\r'), $(adb shell getprop dalvik.vm.heapsize | tr -d '\r')"
adb logcat -c
status=0
./gradlew --no-daemon connectedDebugAndroidTest || status=$?
adb logcat -d -s BreviariumProof:I AndroidRuntime:E | tee "$out/measurements.txt"
if [ "$status" != 0 ]; then
  # Gradle names no cause in the log, only in its report.
  find app/build/outputs/androidTest-results -name '*.xml' -exec grep -h -A 12 '<failure' {} + || true
  exit "$status"
fi

adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell am start -W -n com.epavone.breviarium.proof/com.epavone.breviarium.ProofActivity
sleep 20
adb exec-out screencap -p > "$out/app.png"
