#!/usr/bin/env bash
# Writes the update feed (appcast) for one release DMG, signed with the update key.
#
#   scripts/make_update_feed.sh --dmg dist/WriteRight.dmg --feed appcast.xml \
#       --url-prefix https://github.com/<owner>/<repo>/releases/download/v1.2.0/ \
#       --out dist/feed [--previous old/WriteRight.dmg] [--delta-name WriteRight]
#
# With --previous (the DMG of the release before), a small "delta" file is made as well: an
# installed copy of that release then downloads only what changed, not the whole app. The delta is
# written to --out next to the feed and must be published under --url-prefix like the DMG.
#
# The private key stays in the login keychain. Only the tool that created it (Sparkle's
# generate_keys) may read it there without a question from macOS, so that tool hands it to the
# signing tools through a private file that exists for a moment and is removed again.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SPARKLE_BIN="${ROOT_DIR}/.build/artifacts/sparkle/Sparkle/bin"
KEY_ACCOUNT="${WRITERIGHT_UPDATE_KEY_ACCOUNT:-writeright}"

DMG="" FEED="" URL_PREFIX="" OUT="" PREVIOUS="" DELTA_NAME=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dmg) DMG="$2"; shift 2 ;;
    --feed) FEED="$2"; shift 2 ;;
    --url-prefix) URL_PREFIX="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --previous) PREVIOUS="$2"; shift 2 ;;
    --delta-name) DELTA_NAME="$2"; shift 2 ;;
    *) echo "ERROR: unknown argument $1" >&2; exit 2 ;;
  esac
done
if [[ -z "$DMG" || -z "$FEED" || -z "$URL_PREFIX" || -z "$OUT" ]]; then
  echo "ERROR: --dmg, --feed, --url-prefix and --out are required." >&2
  exit 2
fi
[[ -f "$DMG" ]] || { echo "ERROR: $DMG not found." >&2; exit 1; }
[[ -z "$PREVIOUS" || -f "$PREVIOUS" ]] || { echo "ERROR: $PREVIOUS not found." >&2; exit 1; }
[[ "$URL_PREFIX" == */ ]] || URL_PREFIX="${URL_PREFIX}/"
for tool in generate_keys generate_appcast sign_update; do
  [[ -x "${SPARKLE_BIN}/${tool}" ]] || { echo "ERROR: ${SPARKLE_BIN}/${tool} is missing; run swift build first." >&2; exit 1; }
done

WORK="$(mktemp -d)"
KEY_DIR="$(mktemp -d)"
chmod 700 "$WORK" "$KEY_DIR"
# generate_appcast keeps unpacked copies of what it has seen in a cache of its own. It is emptied
# before, so a feed never depends on an earlier run, and after, so nothing stays behind.
APPCAST_CACHE="${HOME}/Library/Caches/Sparkle_generate_appcast"
cleanup() { rm -rf "$WORK" "$KEY_DIR" "$APPCAST_CACHE"; }
trap cleanup EXIT

# The key, for the length of this script only.
( umask 077; "${SPARKLE_BIN}/generate_keys" --account "$KEY_ACCOUNT" -x "${KEY_DIR}/key" >/dev/null 2>&1 ) || {
  echo "ERROR: no update key for account \"${KEY_ACCOUNT}\" in the login keychain (see README \"Releasing\")." >&2
  exit 1
}
[[ -s "${KEY_DIR}/key" ]] || { echo "ERROR: the update key could not be read." >&2; exit 1; }

DMG_NAME="$(basename "$DMG")"
cp "$DMG" "${WORK}/${DMG_NAME}"
if [[ -n "$PREVIOUS" ]]; then
  cp "$PREVIOUS" "${WORK}/previous-release.dmg"
fi

rm -rf "$APPCAST_CACHE"

"${SPARKLE_BIN}/generate_appcast" \
  --ed-key-file - \
  --download-url-prefix "$URL_PREFIX" \
  --maximum-versions 1 \
  -o "${WORK}/${FEED}" \
  "$WORK" < "${KEY_DIR}/key"

[[ -s "${WORK}/${FEED}" ]] || { echo "ERROR: no feed was written." >&2; exit 1; }

mkdir -p "$OUT"
DELTAS=()
while IFS= read -r DELTA; do
  [[ -n "$DELTA" ]] && DELTAS+=("$DELTA")
done < <(cd "$WORK" && ls *.delta 2>/dev/null || true)

CHANGED=0
# generate_appcast keeps the newest version for every minimum macOS it finds. When a release asks for
# another macOS than the one before, the previous release would stay in the feed as an update of its
# own. It was put in for the delta only, so its entry is taken out.
if grep -q "previous-release.dmg" "${WORK}/${FEED}"; then
  python3 -I - "${WORK}/${FEED}" <<'PY'
import re, sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
kept = re.sub(r"[ \t]*<item>.*?</item>[ \t]*\n?",
              lambda item: "" if "previous-release.dmg" in item.group(0) else item.group(0), text, flags=re.S)
open(path, "w", encoding="utf-8").write(kept)
PY
  CHANGED=1
fi

if [[ ${#DELTAS[@]} -gt 0 && -n "$DELTA_NAME" ]]; then
  # Both apps are called WriteRight, so their delta files would get the same name. Give this one
  # its own, in the feed too.
  for DELTA in "${DELTAS[@]}"; do
    NEW_NAME="${DELTA_NAME}-$(echo "$DELTA" | sed -E 's/^[^0-9]*//')"
    mv "${WORK}/${DELTA}" "${WORK}/${NEW_NAME}"
    DELTA_ESCAPED="$(printf '%s' "$DELTA" | sed -e 's/[.[\*^$/]/\\&/g')"
    sed -i '' -e "s/${DELTA_ESCAPED}/${NEW_NAME}/g" "${WORK}/${FEED}"
  done
  CHANGED=1
fi
# A changed feed has to be signed again.
if [[ "$CHANGED" == 1 ]]; then
  "${SPARKLE_BIN}/sign_update" --ed-key-file - "${WORK}/${FEED}" < "${KEY_DIR}/key" >/dev/null
fi

# The feed must name the new DMG under the given address, and nothing of the previous release.
grep -q "url=\"${URL_PREFIX}${DMG_NAME}\"" "${WORK}/${FEED}" || {
  echo "ERROR: the feed does not point at ${URL_PREFIX}${DMG_NAME}." >&2
  exit 1
}
if grep -q "previous-release.dmg" "${WORK}/${FEED}" || [[ "$(grep -c "<item>" "${WORK}/${FEED}")" != 1 ]]; then
  echo "ERROR: the feed names the previous release as an update." >&2
  exit 1
fi

# Check the result the way an installed copy will: the feed's own signature, and the signature the
# feed gives for the DMG against the DMG that is going to be published.
"${SPARKLE_BIN}/sign_update" --verify --ed-key-file - "${WORK}/${FEED}" < "${KEY_DIR}/key" >/dev/null 2>&1 || {
  echo "ERROR: the signature of the feed does not verify." >&2
  exit 1
}
DMG_SIGNATURE="$(tr '\n' ' ' < "${WORK}/${FEED}" \
  | sed -n "s|.*url=\"${URL_PREFIX}${DMG_NAME}\"[^>]*sparkle:edSignature=\"\([A-Za-z0-9+/=]*\)\".*|\1|p")"
if [[ -z "$DMG_SIGNATURE" ]] \
  || ! "${SPARKLE_BIN}/sign_update" --verify --ed-key-file - "$DMG" "$DMG_SIGNATURE" < "${KEY_DIR}/key" >/dev/null 2>&1; then
  echo "ERROR: the feed's signature for ${DMG_NAME} does not match the file." >&2
  exit 1
fi

cp "${WORK}/${FEED}" "${OUT}/${FEED}"
(cd "$WORK" && ls *.delta 2>/dev/null || true) | while IFS= read -r DELTA; do
  [[ -n "$DELTA" ]] && cp "${WORK}/${DELTA}" "${OUT}/${DELTA}"
done
echo "==> ${OUT}/${FEED}"
(cd "$OUT" && ls -l *.delta 2>/dev/null | awk '{print "    delta: " $NF " (" $5 " bytes)"}' || true)
