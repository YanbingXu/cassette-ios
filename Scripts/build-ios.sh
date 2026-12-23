#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
output="${1:?Usage: Scripts/build-ios.sh /absolute/path/to/build-output}"
"$DEVELOPER_DIR/usr/bin/xcodebuild" -project Cassette.xcodeproj -target Cassette \
  -configuration Debug -sdk iphoneos "SYMROOT=$output/products" "OBJROOT=$output/objects" \
  CODE_SIGNING_ALLOWED=NO build
product="$output/products/Debug-iphoneos/Cassette.app"
test -s "$product/default.metallib"
ls -l "$product/default.metallib"
"$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin/vtool" -show-build "$product/Cassette"
