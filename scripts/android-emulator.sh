#!/usr/bin/env bash
# Build tooling only. On a running emulator (android.yml): the tests, then the test app
# itself, opened and captured. Writes the measurements and the picture to $1.
set -euo pipefail
out="$PWD/$1"
mkdir -p "$out"
cd "$(dirname "$0")/../Android"

adb logcat -c
status=0
./gradlew --no-daemon connectedDebugAndroidTest || status=$?
adb logcat -d -s BreviariumProof:I AndroidRuntime:E | tee "$out/measurements.txt"
[ "$status" = 0 ] || exit "$status"

adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell am start -W -n com.epavone.breviarium.proof/com.epavone.breviarium.ProofActivity
sleep 20
adb exec-out screencap -p > "$out/app.png"
