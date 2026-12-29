#!/usr/bin/env bash
# Build tooling only. Compiles the engine for Android into Android/app/src/main/jniLibs.
# The Swift SDK for Android needs a host toolchain of exactly its own version:
#
#   docker run --rm -v "$PWD:/repo" -w /repo swift:6.4.4-noble scripts/android-engine.sh
#
# ANDROID_NDK_HOME, if set, names an unpacked NDK r30; otherwise it is downloaded.
set -euo pipefail
cd "$(dirname "$0")/.."
swift_version=6.4.4
sdk_sha256=02cbb6152920de71709c135d21e4b6797ee136825f834ed68396246f4a20f770
ndk=android-ndk-r30
ndk_sha1=5107f898313790e449e87eee2183d9a20602dee9 # as Google's repository lists it
# The oldest system the engine is built for; the app's own minimum is higher (minSdk).
api=28

swift --version 2>&1 | grep -q "Swift version $swift_version" || { echo "Swift $swift_version is needed" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if ! command -v curl >/dev/null || ! command -v unzip >/dev/null; then
  apt-get update -qq && apt-get install -y -qq curl unzip >/dev/null
fi
if [ -z "${ANDROID_NDK_HOME:-}" ]; then
  curl -fsSL --retry 3 -o "$work/ndk.zip" "https://dl.google.com/android/repository/$ndk-linux.zip"
  echo "$ndk_sha1  $work/ndk.zip" | sha1sum -c -
  unzip -q "$work/ndk.zip" -d "$work" && rm "$work/ndk.zip"
  export ANDROID_NDK_HOME="$work/$ndk"
fi
if ! swift sdk list 2>/dev/null | grep -q "swift-$swift_version-RELEASE_android"; then
  swift sdk install --checksum "$sdk_sha256" \
    "https://download.swift.org/swift-$swift_version-release/android-sdk/swift-$swift_version-RELEASE/swift-$swift_version-RELEASE_android.artifactbundle.tar.gz"
fi

tools="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64"
build() { # <Swift architecture> <Android's name for it>
  local libs="Android/app/src/main/jniLibs/$2"
  swift build --package-path Packages/BreviariumAndroid --scratch-path "$work/$1" -c release \
    --swift-sdk "$1-unknown-linux-android$api" --static-swift-stdlib --product BreviariumEngine
  mkdir -p "$libs"
  "$tools/bin/llvm-strip" -o "$libs/libBreviariumEngine.so" "$(find "$work/$1" -type f -name libBreviariumEngine.so | head -1)"
  cp "$tools/sysroot/usr/lib/$1-linux-android/libc++_shared.so" "$libs/"
  ls -l "$libs"
}
build aarch64 arm64-v8a
build x86_64 x86_64
