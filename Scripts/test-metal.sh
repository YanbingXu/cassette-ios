#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
xcrun --no-cache --sdk iphoneos metal --version
xcrun --no-cache --sdk iphoneos metal -target air64-apple-ios18.0 -c App/Smoke.metal -o "$scratch/Smoke.air"
xcrun --no-cache --sdk iphoneos metallib "$scratch/Smoke.air" -o "$scratch/default.metallib"
test -s "$scratch/default.metallib"
ls -l "$scratch/default.metallib"
