#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
FULL_DMG="${DIST_DIR}/WriteRight.dmg"
LITE_DMG="${DIST_DIR}/WriteRight-Lite.dmg"

TAG="v1.1.0"
ALLOW_UNNOTARIZED=0

for arg in "$@"; do
  case "$arg" in
    --allow-unnotarized)
      ALLOW_UNNOTARIZED=1
      ;;
    -h|--help)
      echo "Usage: $0 [tag=v1.1.0] [--allow-unnotarized]"
      exit 0
      ;;
    *)
      TAG="$arg"
      ;;
  esac
done

cd "$ROOT_DIR"

if [[ ! -f "$FULL_DMG" || ! -f "$LITE_DMG" ]]; then
  echo "ERROR: Expected both ${FULL_DMG} and ${LITE_DMG}. Run ./scripts/package_dmg.sh first." >&2
  exit 1
fi

if [[ "$ALLOW_UNNOTARIZED" != "1" ]]; then
  echo "==> Verifying Apple notarization staples on DMGs..."
  if ! xcrun stapler validate "$FULL_DMG" >/dev/null 2>&1 || ! xcrun stapler validate "$LITE_DMG" >/dev/null 2>&1; then
    echo "ERROR: DMGs are not notarized/stapled yet." >&2
    echo "       Install your Developer ID Application certificate, store notarytool credentials" >&2
    echo "       (\"WriteRightNotary\"), and re-run ./scripts/package_dmg.sh (or pass --allow-unnotarized)." >&2
    exit 1
  fi
fi

FULL_SHA="$(shasum -a 256 "$FULL_DMG" | awk '{print $1}')"
LITE_SHA="$(shasum -a 256 "$LITE_DMG" | awk '{print $1}')"

echo "==> Pushing main to origin..."
git push --force-with-lease origin main

echo "==> Creating GitHub Release ${TAG}..."
NOTES="$(cat <<EOF
**Designed and built by Yaniv Erel.**

100% local, privacy-first macOS menu-bar and hover-to-pop writing assistant for Apple Silicon Macs (macOS 15+).

### Downloads
- **\`WriteRight.dmg\` (245 MB — Recommended All-in-One Offline):** Bundles our fine-tuned **WriteRight Gemma 3 270M GEC v2** model (~44 ms median on Metal GPU) and standalone \`llama.cpp\` runtime. Zero Homebrew or internet required.
- **\`WriteRight-Lite.dmg\` (15 MB — Lite):** Bundles the standalone \`llama.cpp\` runtime without an embedded model (downloads Gemma 3 1B on first launch, or switch to built-in Apple Intelligence 0 MB in Settings).

### Install
1. Download and open \`WriteRight.dmg\`, then drag **WriteRight** into **Applications**.
2. Open **WriteRight** from **Applications**.
3. Enable **WriteRight** in **System Settings → Privacy & Security → Accessibility**.

### SHA-256 Checksums
- \`WriteRight.dmg\`: \`${FULL_SHA}\`
- \`WriteRight-Lite.dmg\`: \`${LITE_SHA}\`

*Includes \`llama.cpp\` (MIT License) and fine-tuned Google Gemma 3 270M weights subject to the [Gemma Terms of Use](https://ai.google.dev/gemma/terms).*
EOF
)"

gh release create "$TAG" \
  "$FULL_DMG" \
  "$LITE_DMG" \
  --title "WriteRight ${TAG} — Standalone Offline macOS Release" \
  --notes "$NOTES"

echo "==> Published GitHub Release ${TAG}."
