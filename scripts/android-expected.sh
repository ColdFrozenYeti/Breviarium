#!/usr/bin/env bash
# Build tooling only. Makes the two files the Android app carries as assets: the data file,
# the same one the iPhone app has, and the text comparison's Linux result
# (Packages/BreviariumAndroid, OfficeSweep). Run it with the toolchain the oracle audits
# use, so that what Android is compared with is the audited engine:
#
#   docker run --rm -v "$PWD:/repo" -w /repo swift:6.3.3-noble scripts/android-expected.sh
set -euo pipefail
cd "$(dirname "$0")/.."
assets="$PWD/Android/app/src/main/assets"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir -p "$assets"
swift run --package-path Packages/BreviariumKit --scratch-path "$work/kit" -c release \
  BreviariumData data/divinum-officium "$work/breviarium-data.json"
swift run --package-path Packages/BreviariumAndroid --scratch-path "$work/android" -c release \
  OfficeSweep "$work/breviarium-data.json" > "$work/expected-sweep.txt"
if grep ' none$' "$work/expected-sweep.txt"; then
  echo "The offices above could not be assembled." >&2
  exit 1
fi
cp "$work/breviarium-data.json" "$work/expected-sweep.txt" "$assets/"
wc -l "$assets/expected-sweep.txt"
