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
MIN_MACOS="$(awk -F': ' '/^minimum macOS:/ {print $2}' "${DIST_DIR}/BUILD_INFO.txt" 2>/dev/null || true)"
BUILT_FROM="$(awk '/^commit:/ {print $2}' "${DIST_DIR}/BUILD_INFO.txt" 2>/dev/null || true)"

# A release must be exactly what is in the repository: built from a clean, pushed commit.
if [[ -n "$(git status --porcelain)" ]]; then
  echo "ERROR: The working tree has uncommitted changes. Commit them and rebuild the DMGs first." >&2
  exit 1
fi
if [[ -z "$BUILT_FROM" ]] || grep -q "uncommitted changes" "${DIST_DIR}/BUILD_INFO.txt" 2>/dev/null; then
  echo "ERROR: The DMGs in dist/ were not built from a clean commit. Re-run ./scripts/package_dmg.sh." >&2
  exit 1
fi
# Everything that ends up inside the app. Commits made after the build may change other files
# (README, SECURITY.md, this script, tests) without a rebuild; the release tag still goes on the built commit.
PACKAGED_PATHS=(Package.swift Sources scripts/package_dmg.sh LICENSE NOTICE licenses)
if [[ "$BUILT_FROM" != "$(git rev-parse HEAD)" ]]; then
  if ! git merge-base --is-ancestor "$BUILT_FROM" HEAD 2>/dev/null \
    || ! git diff --quiet "$BUILT_FROM" HEAD -- "${PACKAGED_PATHS[@]}"; then
    echo "ERROR: The DMGs in dist/ were built from ${BUILT_FROM:0:7}, and the app's files changed since then. Re-run ./scripts/package_dmg.sh." >&2
    exit 1
  fi
  echo "==> DMGs were built from ${BUILT_FROM:0:7}; later commits changed no file that goes into the app."
fi

echo "==> Pushing main to origin..."
# A plain push: if the remote has commits this copy does not, stop and look, never overwrite them.
git push origin main

echo "==> Creating GitHub Release ${TAG}..."
NOTES="$(cat <<EOF
**Designed and built by Yaniv Erel.**

100% local, privacy-first macOS menu-bar and hover-to-pop writing assistant for Apple Silicon Macs (macOS ${MIN_MACOS:-15} or later).

**English only.** If you also write another language in Latin letters, switch off **Auto-fix obvious typos as I type** in Settings or pause WriteRight in that app.

### Downloads
- **\`WriteRight.dmg\` (245 MB — Recommended All-in-One Offline):** Bundles our fine-tuned **WriteRight Gemma 3 270M GEC v2** model (~44 ms median on Metal GPU) and standalone \`llama.cpp\` runtime. No Homebrew and no internet connection needed.
- **\`WriteRight-Lite.dmg\` (15 MB — Lite):** Bundles the standalone \`llama.cpp\` runtime without an embedded model (asks before downloading Gemma 3 1B on first launch, or switch to built-in Apple Intelligence 0 MB in Settings).

### Install
1. Download and open \`WriteRight.dmg\`, then drag **WriteRight** into **Applications**.
2. Open **WriteRight** from **Applications**.
3. Enable **WriteRight** in **System Settings → Privacy & Security → Accessibility**.

### SHA-256 Checksums
- \`WriteRight.dmg\`: \`${FULL_SHA}\`
- \`WriteRight-Lite.dmg\`: \`${LITE_SHA}\`

*Includes \`llama.cpp\` / \`ggml\` (MIT), OpenSSL and LLVM OpenMP (Apache-2.0), and fine-tuned Google Gemma 3 270M weights. Gemma is provided under and subject to the [Gemma Terms of Use](https://gemma.ai/resources/terms). Licence texts and component versions are inside the app under \`Contents/Resources/licenses/\`.*
EOF
)"

gh release create "$TAG" \
  "$FULL_DMG" \
  "$LITE_DMG" \
  "${DIST_DIR}/SHA256SUMS.txt" \
  --target "$BUILT_FROM" \
  --title "WriteRight ${TAG} — Standalone Offline macOS Release" \
  --notes "$NOTES"

echo "==> Published GitHub Release ${TAG}."
