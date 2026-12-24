#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
developer="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
swift="$developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
sdk="$developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

echo "=== 1/4 Core + Physics + Foldable + USDZ + DSP + Store Regression ==="
"$swift" -swift-version 6 -sdk "$sdk" -module-cache-path "$scratch/cache" \
  Core/*.swift Materials/MaterialScene.swift Materials/USDZChassisLoader.swift Materials/ChassisProvider.swift Audio/TapeDSP.swift Tests/CoreChecks.swift \
  -o "$scratch/core-checks"
"$scratch/core-checks"

echo "=== 2/4 Offline Multi-Sample-Rate Audio Regression ==="
Scripts/test-audio.sh

echo "=== 3/4 Metal Shader Compilation (iOS) ==="
Scripts/test-metal.sh

echo "=== 4/4 Mac GPU Three-Theme & IBL Capture ==="
capture_out="${CASSETTE_CAPTURE_OUT:-$scratch/themes}"
Scripts/capture-materials.sh "$capture_out" v1-themes

echo "ALL AUTOMATED REGRESSION CHECKS PASSED"
