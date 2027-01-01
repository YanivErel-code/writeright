#!/usr/bin/env bash
# Publishes the DMGs in dist/ as a GitHub release, together with the update feeds that tell
# installed copies about it.
#
#   ./scripts/package_dmg.sh        # build, sign and notarize both DMGs from a clean commit
#   ./scripts/publish_release.sh    # tag = the version the DMGs were built as
#
# The release is created in one step with all of its files. Installed copies look at
# releases/latest/download/appcast.xml (appcast-lite.xml for the Lite build), so from that moment
# on they are offered this version.
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
FEED_DIR="${DIST_DIR}/feed"
PREVIOUS_DIR="${DIST_DIR}/previous"
FULL_DMG="${DIST_DIR}/WriteRight.dmg"
LITE_DMG="${DIST_DIR}/WriteRight-Lite.dmg"
REPO="YanivErel-code/writeright"
REPO_URL="https://github.com/${REPO}"

TAG=""
ALLOW_UNNOTARIZED=0

for arg in "$@"; do
  case "$arg" in
    --allow-unnotarized)
      ALLOW_UNNOTARIZED=1
      ;;
    -h|--help)
      echo "Usage: $0 [tag] [--allow-unnotarized]"
      echo "Without a tag, the version the DMGs in dist/ were built as is used (v1.2.0 for 1.2.0)."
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

BUILD_INFO="${DIST_DIR}/BUILD_INFO.txt"
MIN_MACOS="$(awk -F': ' '/^minimum macOS:/ {print $2}' "$BUILD_INFO" 2>/dev/null || true)"
BUILT_FROM="$(awk '/^commit:/ {print $2}' "$BUILD_INFO" 2>/dev/null || true)"
VERSION="$(awk '/^version:/ {print $2}' "$BUILD_INFO" 2>/dev/null || true)"
BUILD_NUMBER="$(awk -F'[()]' '/^version:/ {print $2}' "$BUILD_INFO" 2>/dev/null || true)"

# A release must be exactly what is in the repository: built from a clean, pushed commit.
if [[ -n "$(git status --porcelain)" ]]; then
  echo "ERROR: The working tree has uncommitted changes. Commit them and rebuild the DMGs first." >&2
  exit 1
fi
if [[ -z "$BUILT_FROM" ]] || grep -q "uncommitted changes" "$BUILD_INFO" 2>/dev/null; then
  echo "ERROR: The DMGs in dist/ were not built from a clean commit. Re-run ./scripts/package_dmg.sh." >&2
  exit 1
fi
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
  echo "ERROR: ${BUILD_INFO} does not name a version and build number." >&2
  exit 1
fi
# The release notes promise this macOS. Without the line they would promise a guess.
if [[ ! "$MIN_MACOS" =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
  echo "ERROR: ${BUILD_INFO} does not name the minimum macOS. Re-run ./scripts/package_dmg.sh." >&2
  exit 1
fi
if ! grep -q '^updater: Sparkle ' "$BUILD_INFO"; then
  echo "ERROR: The DMGs in dist/ were built without the updater (a self-signed build). A release" >&2
  echo "       needs a Developer ID build, otherwise the copies people install can never update." >&2
  exit 1
fi
[[ -n "$TAG" ]] || TAG="v${VERSION}"
if [[ "$TAG" != "v${VERSION}" ]]; then
  echo "ERROR: The DMGs in dist/ are version ${VERSION}; they cannot be published as ${TAG}." >&2
  exit 1
fi

# Everything that ends up inside the app or decides what does. Commits made after the build may
# change other files (README, SECURITY.md, CHANGELOG.md, the other release scripts, tests) without a
# rebuild; the release tag still goes on the built commit.
PACKAGED_PATHS=(Package.swift Package.resolved Sources scripts/package_dmg.sh scripts/build_llama_runtime.sh scripts/check_min_macos.sh scripts/make_icon.swift LICENSE NOTICE MODEL.md licenses)
if [[ "$BUILT_FROM" != "$(git rev-parse HEAD)" ]]; then
  if ! git merge-base --is-ancestor "$BUILT_FROM" HEAD 2>/dev/null \
    || ! git diff --quiet "$BUILT_FROM" HEAD -- "${PACKAGED_PATHS[@]}"; then
    echo "ERROR: The DMGs in dist/ were built from ${BUILT_FROM:0:7}, and the app's files changed since then. Re-run ./scripts/package_dmg.sh." >&2
    exit 1
  fi
  echo "==> DMGs were built from ${BUILT_FROM:0:7}; later commits changed no file that goes into the app."
fi

# What is new, from CHANGELOG.md: the lines under "## <version>" up to the next "## ".
WHATS_NEW="$(awk -v v="$VERSION" '
  /^## / { on = ($2 == v); next }
  on { print }
' CHANGELOG.md 2>/dev/null | sed -e '/./,$!d')"
if [[ -z "${WHATS_NEW//[[:space:]]/}" ]]; then
  echo "ERROR: CHANGELOG.md has no section \"## ${VERSION}\". Say what is new before publishing." >&2
  exit 1
fi

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  echo "ERROR: Release ${TAG} exists already. A published version is never replaced; build the next one." >&2
  exit 1
fi

# The words are in two parts, so that this line is not one of them.
if grep -n "TO FILL"" IN" README.md MODEL.md NOTICE SECURITY.md scripts/publish_release.sh >&2; then
  echo "ERROR: Figures of the model are still missing in the lines above." >&2
  exit 1
fi

# What a copy can download must be there before the copy that offers it: the model inside the full app, which a
# Lite copy starts with, and the other one, which Settings offers. Each with the size and the checksum that are entered in
# MeasuredModel.swift (two trainings of one model have the same size), and in the release that is named there.
DOWNLOADS="$("${ROOT_DIR}/scripts/enter_model.sh" --downloads)" || exit 1
while read -r MODEL_NAME MODEL_BYTES MODEL_SHA256 MODEL_RELEASE; do
  PUBLISHED_MODELS="$(gh release view "$MODEL_RELEASE" --repo "$REPO" --json assets -q '.assets[] | "\(.name) \(.size) \(.digest)"' 2>/dev/null </dev/null || true)"
  if ! grep -qxF "${MODEL_NAME} ${MODEL_BYTES} sha256:${MODEL_SHA256}" <<< "$PUBLISHED_MODELS"; then
    echo "ERROR: The release ${MODEL_RELEASE} does not hold ${MODEL_NAME} with ${MODEL_BYTES} bytes and the checksum ${MODEL_SHA256}. It holds:" >&2
    echo "${PUBLISHED_MODELS:-nothing}" >&2
    echo "       A copy could not download that model. Publish the file first, as a release that is not \"latest\"." >&2
    exit 1
  fi
done <<< "$DOWNLOADS"

# The model inside the full app, for the text of the release. It has to be the one that was packed: package_dmg.sh
# takes another file when it is told to (WRITERIGHT_ANY_MODEL).
read -r INSIDE_NAME INSIDE_BYTES INSIDE_SHA256 _ <<< "$DOWNLOADS"
if ! grep -qxF "model: ${INSIDE_NAME} sha256 ${INSIDE_SHA256}" "$BUILD_INFO"; then
  echo "ERROR: WriteRight.dmg does not have ${INSIDE_NAME} inside as it is entered (${INSIDE_SHA256:0:16}). It has:" >&2
  grep '^model: ' "$BUILD_INFO" >&2 || echo "no model" >&2
  echo "       Re-run ./scripts/package_dmg.sh." >&2
  exit 1
fi
INSIDE_MB=$(( (INSIDE_BYTES + 524288) / 1048576 ))
# With how long each of them takes for a line, as README.md says.
# WITH ANOTHER FILE: its time for a line, here, in README.md and in CHANGELOG.md.
case "$INSIDE_NAME" in
  *-0.6b-*) INSIDE_SIZE="0.6B"; INSIDE_LINE_MS="55" ;;
  *-1.7b-*) INSIDE_SIZE="1.7B"; INSIDE_LINE_MS="85" ;;
  *) echo "ERROR: ${INSIDE_NAME} is neither the 0.6B nor the 1.7B." >&2; exit 1 ;;
esac

# The release before this one. If it can update itself (it has a feed), its DMGs are fetched so that
# its copies download only what changed, and its build number is checked: an installed copy takes
# an update only when the build number is higher than its own.
rm -rf "$FEED_DIR" "$PREVIOUS_DIR"
mkdir -p "$FEED_DIR" "$PREVIOUS_DIR"
# Both lookups stop the script when GitHub cannot be asked: carrying on would skip the check below.
# The one marked "latest" counts, which is where installed copies look, and not the newest: a language
# model has a release of its own (model-1b-1, model-reader-1, model-reader-2), without an app in it.
PREVIOUS_TAG="$(gh release list --repo "$REPO" --exclude-drafts --exclude-pre-releases --limit 100 --json tagName,isLatest -q '[.[] | select(.isLatest)][0].tagName // ""')"
PREVIOUS_ASSETS=""
if [[ -n "$PREVIOUS_TAG" ]]; then
  PREVIOUS_ASSETS="$(gh release view "$PREVIOUS_TAG" --repo "$REPO" --json assets -q '.assets[].name')"
fi
if grep -qx 'appcast.xml' <<< "$PREVIOUS_ASSETS"; then
  echo "==> Fetching ${PREVIOUS_TAG} to make small update files from it..."
  gh release download "$PREVIOUS_TAG" --repo "$REPO" --dir "$PREVIOUS_DIR" \
    --pattern WriteRight.dmg --pattern WriteRight-Lite.dmg --pattern appcast.xml
  PREVIOUS_BUILD="$(sed -n 's/.*<sparkle:version>\([0-9]*\)<\/sparkle:version>.*/\1/p' "${PREVIOUS_DIR}/appcast.xml" | sort -n | tail -1)"
  if [[ -z "$PREVIOUS_BUILD" || "$BUILD_NUMBER" -le "$PREVIOUS_BUILD" ]]; then
    echo "ERROR: Build number ${BUILD_NUMBER} is not higher than the published ${PREVIOUS_BUILD:-?} (${PREVIOUS_TAG})." >&2
    echo "       Raise APP_BUILD in scripts/package_dmg.sh and rebuild; installed copies would ignore this release." >&2
    exit 1
  fi
else
  echo "==> No earlier release with an updater: this one is offered as a whole download only."
fi

echo "==> Writing the signed update feeds..."
make_feed() { # <dmg> <feed file> <name for the small update files>
  local ARGS=(--dmg "$1" --feed "$2" --url-prefix "${REPO_URL}/releases/download/${TAG}/" --out "$FEED_DIR" --delta-name "$3")
  if [[ -f "${PREVIOUS_DIR}/$(basename "$1")" ]]; then
    ARGS+=(--previous "${PREVIOUS_DIR}/$(basename "$1")")
  fi
  bash "${ROOT_DIR}/scripts/make_update_feed.sh" "${ARGS[@]}"
  # The feed is made from what is inside the DMG, so this also proves the DMG is the version it
  # is published as.
  if ! grep -q "<sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>" "${FEED_DIR}/$2" \
    || ! grep -q "<sparkle:version>${BUILD_NUMBER}</sparkle:version>" "${FEED_DIR}/$2"; then
    echo "ERROR: ${FEED_DIR}/$2 does not offer version ${VERSION} (${BUILD_NUMBER})." >&2
    exit 1
  fi
}
make_feed "$FULL_DMG" appcast.xml WriteRight
make_feed "$LITE_DMG" appcast-lite.xml WriteRight-Lite

megabytes() { echo $(( ($(stat -f %z "$1") + 524288) / 1048576 )); }
FULL_SHA="$(shasum -a 256 "$FULL_DMG" | awk '{print $1}')"
LITE_SHA="$(shasum -a 256 "$LITE_DMG" | awk '{print $1}')"
FULL_MB="$(megabytes "$FULL_DMG")"
LITE_MB="$(megabytes "$LITE_DMG")"

echo "==> Pushing main to origin..."
# A plain push: if the remote has commits this copy does not, stop and look, never overwrite them.
git push origin main

echo "==> Creating GitHub Release ${TAG}..."
# No apostrophes inside this text: the bash that ships with macOS cannot read one here.
NOTES="$(cat <<EOF
**Designed and built by Yaniv Erel.**

100% local, privacy-first macOS menu-bar and hover-to-pop writing assistant for Apple Silicon Macs (macOS ${MIN_MACOS} or later).

**English only.** If you also write another language in Latin letters, switch off **Auto-fix obvious typos as I type** in Settings or pause WriteRight in that app.

### New in ${VERSION}
${WHATS_NEW}

### Downloads
- **\`WriteRight.dmg\` (${FULL_MB} MB — Recommended All-in-One Offline):** Bundles our own model, **WriteRight Qwen3 ${INSIDE_SIZE}** (${INSIDE_MB} MB, ${INSIDE_LINE_MS} ms for a line on Metal GPU), and standalone \`llama.cpp\` runtime. No Homebrew and no internet connection needed.
- **\`WriteRight-Lite.dmg\` (${LITE_MB} MB — Lite):** Bundles the standalone \`llama.cpp\` runtime without an embedded model (asks before downloading the same model, ${INSIDE_MB} MB, on first launch, or switch to built-in Apple Intelligence 0 MB in Settings).

The other files of this release (\`appcast.xml\`, \`appcast-lite.xml\`, \`.delta\`) are read by the updater inside the app. You do not need them.

### Install
1. Download and open \`WriteRight.dmg\`, then drag **WriteRight** into **Applications**.
2. Open **WriteRight** from **Applications**.
3. Enable **WriteRight** in **System Settings → Privacy & Security → Accessibility**.

From version 1.2.0 on, WriteRight updates itself: **Settings → Updates**, or **Check for Updates** in its menu-bar menu. Version 1.1.0 and earlier have no updater; install this version once by hand as above.

### SHA-256 Checksums
- \`WriteRight.dmg\`: \`${FULL_SHA}\`
- \`WriteRight-Lite.dmg\`: \`${LITE_SHA}\`

*Includes \`llama.cpp\` / \`ggml\` (MIT), Sparkle (MIT), and the weights of a model made from Qwen3-${INSIDE_SIZE} (Apache License 2.0), trained among other texts on the BEA-2019 learner texts, which are for non-commercial use. Licence texts and component versions are inside the app under \`Contents/Resources/licenses/\`.*
EOF
)"

ASSETS=("$FULL_DMG" "$LITE_DMG" "${DIST_DIR}/SHA256SUMS.txt" "${FEED_DIR}/appcast.xml" "${FEED_DIR}/appcast-lite.xml")
for DELTA in "${FEED_DIR}"/*.delta; do
  [[ -f "$DELTA" ]] && ASSETS+=("$DELTA")
done

# With files given, gh uploads them to a draft and publishes the release when all are there, so the
# feeds never point at a file that is still missing.
gh release create "$TAG" "${ASSETS[@]}" \
  --repo "$REPO" \
  --target "$BUILT_FROM" \
  --latest \
  --title "WriteRight ${TAG}" \
  --notes "$NOTES"

echo "==> Published GitHub Release ${TAG}. Checking what installed copies will now see..."
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT
for FEED in appcast.xml appcast-lite.xml; do
  OK=0
  for _ in 1 2 3 4 5 6; do
    if curl -fsSL -o "${CHECK_DIR}/${FEED}" "${REPO_URL}/releases/latest/download/${FEED}" \
      && cmp -s "${CHECK_DIR}/${FEED}" "${FEED_DIR}/${FEED}"; then
      OK=1
      break
    fi
    sleep 5
  done
  if [[ "$OK" != "1" ]]; then
    echo "ERROR: ${REPO_URL}/releases/latest/download/${FEED} is not the feed that was just published." >&2
    echo "       Installed copies will not see ${TAG} until that address serves it. Look at the release page." >&2
    exit 1
  fi
  echo "    ${FEED}: served as published"
done
echo "==> Done."
