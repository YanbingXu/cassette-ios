#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sim_id="${1:-5613250B-99C9-4AC5-AA9A-05E8DDB38964}"
xcodebuild test \
  -project Cassette.xcodeproj \
  -scheme Cassette \
  -sdk iphonesimulator \
  -destination "platform=iOS Simulator,id=$sim_id" \
  CODE_SIGNING_ALLOWED=NO \
  ONLY_ACTIVE_ARCH=YES
