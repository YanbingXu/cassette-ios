#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
developer="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
swift="$developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
sdk="$developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
"$swift" -swift-version 6 -sdk "$sdk" -module-cache-path "$scratch/cache" Core/*.swift Audio/*.swift Tests/AudioChecks.swift -o "$scratch/audio-checks"
"$scratch/audio-checks" "$scratch"
