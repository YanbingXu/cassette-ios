#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
tools="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin"
sdk="$DEVELOPER_DIR/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk"
output="${1:?Usage: Scripts/build-ios-direct.sh /absolute/path/to/new/Cassette.app}"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

"$tools/swiftc" -swift-version 6 -sdk "$sdk" -target arm64-apple-ios18.0 \
  -Xlinker -no_adhoc_codesign -module-cache-path "$scratch/cache" \
  Core/*.swift Audio/*.swift Materials/*.swift App/*.swift -o "$scratch/Cassette"
xcrun --no-cache --sdk iphoneos metal -target air64-apple-ios18.0 -c App/Smoke.metal -o "$scratch/Smoke.air"
xcrun --no-cache --sdk iphoneos metal -target air64-apple-ios18.0 -c Materials/MaterialStudy.metal -o "$scratch/MaterialStudy.air"
xcrun --no-cache --sdk iphoneos metallib "$scratch/Smoke.air" "$scratch/MaterialStudy.air" -o "$scratch/default.metallib"
cp App/Info.plist "$scratch/Info.plist"
plutil -replace CFBundleIdentifier -string local.cassette.smoke "$scratch/Info.plist"
plutil -replace CFBundleExecutable -string Cassette "$scratch/Info.plist"
plutil -replace CFBundleName -string Cassette "$scratch/Info.plist"
plutil -insert MinimumOSVersion -string 18.0 "$scratch/Info.plist"
plutil -insert CFBundleSupportedPlatforms -json '["iPhoneOS"]' "$scratch/Info.plist"
plutil -insert UIDeviceFamily -json '[1]' "$scratch/Info.plist"
plutil -lint "$scratch/Info.plist"
mkdir "$output"
cp "$scratch"/{Cassette,default.metallib,Info.plist} "$output/"
ls -l "$output"
"$tools/vtool" -show-build "$output/Cassette"
