#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
developer="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
swift="$developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
sdk="$developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
"$swift" -version
"$swift" -swift-version 6 -sdk "$sdk" -module-cache-path "$scratch/cache" Core/*.swift Materials/MaterialScene.swift Materials/USDZChassisLoader.swift Materials/ChassisProvider.swift Audio/TapeDSP.swift Tests/CoreChecks.swift -o "$scratch/core-checks"
"$scratch/core-checks"
