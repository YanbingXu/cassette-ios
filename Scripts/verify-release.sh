#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "=== [1/4] Required Open-Source & Governance Files ==="
required_files=(
  "LICENSE"
  "README.md"
  "CONTRIBUTING.md"
  "CHANGELOG.md"
  "ThirdPartyNotices.md"
  "PRIVACY.md"
  "SECURITY.md"
  "PROVENANCE.json"
  "ASSET-MANIFEST.json"
  "Schemas/chassis-v1.schema.json"
  "docs/USDZ-SPEC.md"
  "docs/ARCHITECTURE.md"
  "docs/ADD-A-THEME.md"
  "docs/ADD-A-CHASSIS.md"
  "evidence/V1.5/device/D01-D14-MATRIX.md"
)
for f in "${required_files[@]}"; do
  if [[ ! -f "$f" ]]; then
    echo "FAIL: missing required open-source file: $f" >&2
    exit 1
  fi
done
echo "PASS: all ${#required_files[@]} required governance & documentation files present"

echo "=== [2/4] Personal Path Leak Audit ==="
leaks="$(grep -rnE '/Users/[A-Za-z0-9._-]+' App Audio Core Materials Tests Scripts docs Schemas Examples README.md CONTRIBUTING.md HANDOFF.md CHANGELOG.md PRIVACY.md SECURITY.md ThirdPartyNotices.md PROVENANCE.json ASSET-MANIFEST.json 2>/dev/null || true)"
if [[ -n "$leaks" ]]; then
  echo "FAIL: detected personal local path leak:" >&2
  echo "$leaks" >&2
  exit 1
fi
echo "PASS: zero personal path leaks found"

echo "=== [3/4] JSON Schema, Provenance & Example Validation ==="
for jf in PROVENANCE.json ASSET-MANIFEST.json Schemas/chassis-v1.schema.json Examples/StarterTheme/theme-starter.json Examples/StarterCassette/cassette-starter.json; do
  python3 -m json.tool "$jf" >/dev/null
done
echo "PASS: all JSON manifests, schemas, and examples are valid JSON"

echo "=== [4/4] Host Core + Audio Regression Checks ==="
bash Scripts/test-core.sh
bash Scripts/test-audio.sh

echo "ALL RELEASE VERIFICATION CHECKS PASSED"
