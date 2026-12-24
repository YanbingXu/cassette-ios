#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
tools="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin"
sdk="$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
output="${1:?Usage: Scripts/capture-materials.sh /absolute/path/to/output [t04|t05|t12]}"
mode="${2:-t04}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$output"
xcrun --no-cache --sdk macosx metal -c Materials/MaterialStudy.metal -o "$scratch/MaterialStudy.air"
xcrun --no-cache --sdk macosx metallib "$scratch/MaterialStudy.air" -o "$scratch/MaterialStudy.metallib"
"$tools/swiftc" -swift-version 6 -sdk "$sdk" -module-cache-path "$scratch/cache" \
  Core/Deck.swift Core/PlaybackSource.swift Core/PlaybackDiagnostics.swift Core/CassetteDesign.swift Core/DriveTrain.swift Core/LibraryStore.swift Core/ArtworkGenerator.swift Materials/MaterialScene.swift Materials/MaterialRenderer.swift Tests/CaptureMaterials.swift -o "$scratch/material-study"
"$scratch/material-study" "$scratch/MaterialStudy.metallib" "$output" "$mode"
