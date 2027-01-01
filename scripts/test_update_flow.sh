#!/usr/bin/env bash
# Tests the in-app updater for real: two versions of a test copy are built, signed and packaged like
# a release, and the older one has to update itself to the newer one from a feed served by this Mac.
#
#   ./scripts/test_update_flow.sh
#
# What it proves, each with a copy that is started fresh:
#   1. "Install automatically": finds, downloads, installs and reopens by itself, without a window.
#   2. "Tell me": finds the new version and downloads nothing.
#   3. The Update button: check, download, install, reopen.
#   4. The Check button on the newest version: says so.
#   5. Before the "keep up to date?" question is answered, nothing is fetched at all.
#   6. Answering it with "automatically" leads to an update.
#   7. A feed that was changed after signing is ignored: by the button, in the background, and
#      also once the updater's own fallback for feeds that keep failing would let it through.
#   8. A download that was changed after signing is refused.
#   9. An older version is never installed over a newer one.
#  10. A feed address that another program wrote into the settings is not used.
#  11. The next look comes by itself, an hour after the last one, and the update installs.
#  12. The Check button installs what it finds when updates install automatically.
#  13. The requests carry the app's name and version and nothing else about the Mac.
#
# The test copy has the bundle identifier com.yaniverel.writeright.updatetest: its own settings, its
# own data folder, and no Accessibility permission, so it never sees a key press. The installed
# WriteRight is not touched. The signing key of the test stays in the login keychain under the account
# "writeright-update-test" for the next run; it signs nothing that a released copy would accept. Needs a Developer ID certificate (a self-signed build has no updater).
# Takes about five minutes. Test 1 and 6 wait until the keyboard has been quiet for half a minute,
# and test 3 opens a WriteRight window for a moment when the screen is unlocked.
set -euo pipefail

export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TEST_ID="com.yaniverel.writeright.updatetest"
KEY_ACCOUNT="writeright-update-test"
PORT="${WRITERIGHT_TEST_PORT:-18777}"
WORK="${ROOT_DIR}/.build/update-test"
APP="${WORK}/install/WriteRight.app"
EXE="${APP}/Contents/MacOS/WriteRight"
SPARKLE_BIN="${ROOT_DIR}/.build/artifacts/sparkle/Sparkle/bin"
OLD_VERSION="0.9.1" OLD_BUILD="901"
NEW_VERSION="0.9.2" NEW_BUILD="902"
SERVER_PID=""
FAILED=0

say() { printf '%s\n' "$*"; }
pass() { say "  ok    $*"; }
fail() { say "  FAIL  $*"; FAILED=1; }

stop_copy() {
  pkill -TERM -f "^${EXE}" 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "^${EXE}" >/dev/null 2>&1 || return 0; sleep 0.3; done
  pkill -KILL -f "^${EXE}" 2>/dev/null || true
}

cleanup() {
  stop_copy
  if [[ -n "$SERVER_PID" ]]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  defaults delete "$TEST_ID" >/dev/null 2>&1 || true
  rm -rf "${HOME}/Library/Application Support/WriteRight-updatetest" \
         "${HOME}/Library/Caches/${TEST_ID}" \
         "${HOME}/Library/HTTPStorages/${TEST_ID}" \
         "${HOME}/Library/HTTPStorages/${TEST_ID}.binarycookies" \
         "${HOME}/Library/Preferences/${TEST_ID}.plist"
}
trap cleanup EXIT

installed_build() { defaults read "${APP}/Contents/Info" CFBundleVersion 2>/dev/null || echo none; }
copy_pid() { pgrep -f "^${EXE}" 2>/dev/null | head -1 || true; }

# Everything the copy has logged about updates since the scenario began.
update_log() {
  log show --start "$SCENARIO_START" --style compact \
    --predicate "subsystem == \"${TEST_ID}\" AND category == \"updates\"" 2>/dev/null \
    | sed -n 's/.*update: //p'
}

# wait_for <seconds> <text>: true once the update log holds a line with that text.
wait_for() {
  local DEADLINE=$(( $(date +%s) + $1 ))
  while (( $(date +%s) < DEADLINE )); do
    if update_log | grep -qF -- "$2"; then return 0; fi
    sleep 2
  done
  return 1
}

requests() { tail -n +"$(( REQUESTS_BEFORE + 1 ))" "${WORK}/http.log" 2>/dev/null | grep -c " GET /$1" || true; }

# scenario <name> <old|new> <checks 0|1|-> <installs 0|1|-> [button]
# Puts that version in place, writes the person's choice ("-" = never asked) and starts the copy.
scenario() {
  say ""
  say "$1"
  stop_copy
  rm -rf "$APP"
  mkdir -p "$(dirname "$APP")"
  cp -R "${WORK}/$2.app" "$APP"
  defaults delete "$TEST_ID" >/dev/null 2>&1 || true
  if [[ "$3" != "-" ]]; then
    defaults write "$TEST_ID" wr.update.preferenceAsked -bool YES
    defaults write "$TEST_ID" SUEnableAutomaticChecks -bool "$([[ "$3" == 1 ]] && echo YES || echo NO)"
    defaults write "$TEST_ID" SUAutomaticallyUpdate -bool "$([[ "$4" == 1 ]] && echo YES || echo NO)"
    defaults write "$TEST_ID" SUHasLaunchedBefore -bool YES
  fi
  if [[ -n "${PLANTED_FEED:-}" ]]; then
    defaults write "$TEST_ID" SUFeedURL -string "$PLANTED_FEED"
  fi
  if [[ -n "${PLANTED_FAILURE_DATE:-}" ]]; then
    defaults write "$TEST_ID" SUInitialFailedFeedSigningValidationDate -date "$PLANTED_FAILURE_DATE"
  fi
  if [[ -n "${PLANTED_LAST_CHECK:-}" ]]; then
    defaults write "$TEST_ID" SULastCheckTime -date "$PLANTED_LAST_CHECK"
  fi
  # Somebody may be working at this Mac: the copy opens no window and asks no question by itself,
  # at this start and at every restart during the scenario. (Only a copy with a test identifier
  # reads this switch.)
  defaults write "$TEST_ID" wr.test.staysHidden -bool YES
  # An automatic install waits until nobody has typed for half a minute. The test must not depend
  # on that person: the copy is told that nobody types. (The rule itself has unit tests.)
  defaults write "$TEST_ID" wr.test.nobodyTypes -bool YES
  REQUESTS_BEFORE="$(wc -l < "${WORK}/http.log" | tr -d ' ')"
  SCENARIO_START="$(date '+%Y-%m-%d %H:%M:%S')"
  sleep 1
  # Through LaunchServices, never as a child of this shell: a child of a terminal that has the
  # Accessibility permission would inherit it.
  if [[ -n "${5:-}" ]]; then
    open -g --env "WRITERIGHT_UPDATE_TEST_ACTION=$5" "$APP"
  else
    open -g "$APP"
  fi
  wait_for 20 "started, version" || fail "the copy did not start"
}

# The copy reopened as the new version.
expect_updated() {
  local DEADLINE=$(( $(date +%s) + $1 ))
  while (( $(date +%s) < DEADLINE )); do
    if [[ "$(installed_build)" == "$NEW_BUILD" ]] && update_log | grep -qF "started, version ${NEW_VERSION}"; then
      codesign --verify --deep --strict "$APP" 2>/dev/null \
        && pass "updated to ${NEW_VERSION}, reopened, signature valid" \
        || fail "updated, but the installed copy has a broken signature"
      return 0
    fi
    sleep 2
  done
  fail "not updated within $1 s (installed build $(installed_build)); log: $(update_log | tr '\n' ';')"
  return 0
}

expect_not_updated() {
  [[ "$(installed_build)" == "$1" ]] && pass "installed build is still $1" || fail "installed build is $(installed_build), expected $1"
}

# ---------------------------------------------------------------------------------------------

if ! security find-identity -v -p codesigning | grep -q "Developer ID Application:"; then
  say "A Developer ID certificate is needed: a self-signed build is made without the updater."
  exit 1
fi
if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  say "Port ${PORT} is in use. Set WRITERIGHT_TEST_PORT to another one."
  exit 1
fi

cd "$ROOT_DIR"
rm -rf "$WORK"
mkdir -p "$WORK/serve" "$WORK/serve-old"
: > "${WORK}/http.log"

say "==> A signing key for the test (kept in the login keychain as \"${KEY_ACCOUNT}\")"
swift build -c release --disable-keychain >/dev/null
"${SPARKLE_BIN}/generate_keys" --account "$KEY_ACCOUNT" >/dev/null 2>&1 || true
TEST_PUBLIC_KEY="$("${SPARKLE_BIN}/generate_keys" --account "$KEY_ACCOUNT" -p | tr -d '\n')"
[[ "$TEST_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]] || { say "No test key."; exit 1; }

package() { # <version> <build> <name> <minimum macOS>
  say "==> Packaging test version $1"
  WRITERIGHT_BUNDLE_ID="$TEST_ID" WRITERIGHT_VERSION="$1" WRITERIGHT_BUILD="$2" \
  WRITERIGHT_FEED_BASE="http://127.0.0.1:${PORT}" WRITERIGHT_ALLOW_LOCAL_FEED=1 \
  WRITERIGHT_UPDATE_KEY="$TEST_PUBLIC_KEY" WRITERIGHT_SKIP_NOTARIZE=1 WRITERIGHT_LITE_ONLY=1 WRITERIGHT_ANY_MODEL=1 \
  WRITERIGHT_DIST_DIR="${WORK}/dist" WRITERIGHT_STAGE_DIR="${WORK}/stage" WRITERIGHT_INSTALL=0 \
  WRITERIGHT_MIN_MACOS="$4" \
    bash "${ROOT_DIR}/scripts/package_dmg.sh" > "${WORK}/package-$3.log" 2>&1 \
    || { say "Packaging failed, see ${WORK}/package-$3.log"; exit 1; }
  cp -R "${WORK}/stage/Lite/WriteRight.app" "${WORK}/$3.app"
  cp "${WORK}/dist/WriteRight-Lite.dmg" "${WORK}/$3.dmg"
}
# Two different minimums: the feed must offer the new version alone also when a release asks for
# another macOS than the one before.
package "$OLD_VERSION" "$OLD_BUILD" old 26.1
package "$NEW_VERSION" "$NEW_BUILD" new 26.0

say "==> Feeds"
export WRITERIGHT_UPDATE_KEY_ACCOUNT="$KEY_ACCOUNT"
mkdir -p "${WORK}/in-new" "${WORK}/in-old"
cp "${WORK}/new.dmg" "${WORK}/in-new/WriteRight-Lite.dmg"
cp "${WORK}/old.dmg" "${WORK}/in-old/WriteRight-Lite.dmg"
bash "${ROOT_DIR}/scripts/make_update_feed.sh" --dmg "${WORK}/in-new/WriteRight-Lite.dmg" --feed appcast-lite.xml \
  --url-prefix "http://127.0.0.1:${PORT}/" --out "${WORK}/good" \
  --previous "${WORK}/in-old/WriteRight-Lite.dmg" --delta-name WriteRight-Lite > "${WORK}/feed.log" 2>&1
cp "${WORK}/in-new/WriteRight-Lite.dmg" "${WORK}/good/WriteRight-Lite.dmg"
# For test 9: a correctly signed feed that offers the OLD version.
bash "${ROOT_DIR}/scripts/make_update_feed.sh" --dmg "${WORK}/in-old/WriteRight-Lite.dmg" --feed appcast-lite.xml \
  --url-prefix "http://127.0.0.1:${PORT}/" --out "${WORK}/serve-old" >> "${WORK}/feed.log" 2>&1
cp "${WORK}/in-old/WriteRight-Lite.dmg" "${WORK}/serve-old/WriteRight-Lite.dmg"
ls "${WORK}/good"/*.delta >/dev/null 2>&1 && pass "feed and delta written" || fail "no delta was made"
if [[ "$(grep -c "<item>" "${WORK}/good/appcast-lite.xml")" == 1 ]] \
  && grep -q "<sparkle:version>${NEW_BUILD}</sparkle:version>" "${WORK}/good/appcast-lite.xml"; then
  pass "the feed offers the new version alone"
else
  fail "the feed offers more than the new version"
fi

serve() { # <folder>: what the feed address answers with from now on
  rm -rf "${WORK}/serve"
  cp -R "$1" "${WORK}/serve"
}
serve "${WORK}/good"
# Serves the folder "serve" and writes down, for every request, what the copy sent with it.
( cd "$WORK" && exec python3 -I -c '
import http.server, sys
class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory="serve", **kwargs)
    def log_message(self, format, *args):
        sent = sorted(name.lower() for name in self.headers.keys())
        sys.stderr.write("%s GET %s | agent=%s | language=%s | headers=%s\n" % (
            self.log_date_time_string(), self.path, self.headers.get("User-Agent", ""),
            self.headers.get("Accept-Language", ""), ",".join(sent)))
        sys.stderr.flush()
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
' "$PORT" >> "${WORK}/http.log" 2>&1 ) &
SERVER_PID=$!
sleep 1
curl -fsS -o /dev/null "http://127.0.0.1:${PORT}/appcast-lite.xml" || { say "The feed server did not start."; exit 1; }
# From here on the log holds only what the test copies ask for.
: > "${WORK}/http.log"

# 1 -------------------------------------------------------------------------------------------
scenario "1. Install automatically" old 1 1
expect_updated 240
[[ "$(requests WriteRight-Lite-)" -ge 1 && "$(requests WriteRight-Lite.dmg)" == 0 ]] \
  && pass "only the small delta was downloaded" || fail "expected the delta and not the whole DMG"
# The app logs this line at the place where it skips opening its window.
update_log | grep -qF "quiet start, version ${NEW_VERSION}" \
  && pass "the reopened copy started without a window" || fail "the reopened copy did not start quietly; log: $(update_log | tr '\n' ';')"

# 2 -------------------------------------------------------------------------------------------
scenario "2. Tell me when a new version is out" old 1 0
wait_for 30 "available ${NEW_VERSION}" && pass "new version shown" || fail "no \"available\"; log: $(update_log | tr '\n' ';')"
sleep 5
[[ "$(requests WriteRight-Lite)" == 0 ]] && pass "nothing was downloaded" || fail "something was downloaded"
expect_not_updated "$OLD_BUILD"

# 3 -------------------------------------------------------------------------------------------
scenario "3. The Update button" old 0 0 install
expect_updated 120
for step in "checking" "installing ${NEW_VERSION}"; do
  update_log | grep -qF "$step" && pass "went through \"$step\"" || fail "never reached \"$step\""
done
# The person pressed the button, so this reopening is not a quiet one: the app would show its
# window again (the copy under test is told to keep it closed, see "scenario").
update_log | grep -qF "quiet start, version ${NEW_VERSION}" \
  && fail "the reopened copy took this for a quiet restart after an update the person asked for" || pass "the reopened copy does not take it for a quiet restart"

# 4 -------------------------------------------------------------------------------------------
scenario "4. The Check button on the newest version" new 0 0 check
wait_for 30 "up to date" && pass "says it is the newest version" || fail "no answer; log: $(update_log | tr '\n' ';')"

# 5 -------------------------------------------------------------------------------------------
scenario "5. Nothing is fetched before the question is answered" old - -
sleep 25
[[ "$(requests '')" == 0 ]] && pass "no request at all in 25 s" || fail "the copy fetched something before being allowed to"
update_log | grep -qF "started, version ${OLD_VERSION}, manual" && pass "starts as \"only when I ask\"" || fail "unexpected start state"

# 6 -------------------------------------------------------------------------------------------
scenario "6. Answering the question with \"automatically\"" old - - automatic
expect_updated 240

# 7 -------------------------------------------------------------------------------------------
cp -R "${WORK}/good" "${WORK}/changed-feed"
sed -i '' -e "s/<title>${NEW_VERSION}<\/title>/<title>${NEW_VERSION} <\/title>/" "${WORK}/changed-feed/appcast-lite.xml"
cmp -s "${WORK}/good/appcast-lite.xml" "${WORK}/changed-feed/appcast-lite.xml" && fail "the feed was not changed"
serve "${WORK}/changed-feed"
# Nothing from such a feed may be shown, downloaded or installed.
changed_feed_was_ignored() {
  [[ "$(requests appcast-lite.xml)" -ge 1 ]] && pass "the feed was fetched" || fail "the feed was not even fetched"
  [[ "$(requests WriteRight-Lite)" == 0 ]] && pass "nothing was downloaded" || fail "a download was started from a changed feed"
  if update_log | grep -qE "available |downloading |preparing [0-9]|ready to install|installing "; then
    fail "a version from the changed feed was taken up; log: $(update_log | tr '\n' ';')"
  else
    pass "no version from it was offered"
  fi
  expect_not_updated "$OLD_BUILD"
}
scenario "7. A feed that was changed after signing" old 1 1
sleep 30
changed_feed_was_ignored

scenario "7b. The Update button against the changed feed" old 0 0 install
wait_for 40 "failed (" && pass "refused: $(update_log | grep -F 'failed (' | tail -1 | cut -c1-110)" || fail "no refusal; log: $(update_log | tr '\n' ';')"
changed_feed_was_ignored

# After some weeks of failed signatures Sparkle stops dropping such a feed and hands its versions
# over in a reduced form. It keeps the date of the first failure in the app's settings, where any
# program can write. With an old date there, the app itself has to turn the feed down.
PLANTED_FAILURE_DATE="2026-01-01T00:00:00Z"
scenario "7c. The same, with a first failure that lies months back" old 0 0 install
PLANTED_FAILURE_DATE=""
wait_for 40 "failed (" && pass "refused: $(update_log | grep -F 'failed (' | tail -1 | cut -c1-110)" || fail "no refusal; log: $(update_log | tr '\n' ';')"
update_log | grep -qF "list of versions rejected" && pass "turned down by the app's own check" || fail "the app's own check did not run"
changed_feed_was_ignored

PLANTED_FAILURE_DATE="2026-01-01T00:00:00Z"
scenario "7d. The same, with updates set to install automatically" old 1 1
PLANTED_FAILURE_DATE=""
sleep 30
changed_feed_was_ignored

# 8 -------------------------------------------------------------------------------------------
cp -R "${WORK}/good" "${WORK}/changed-files"
for f in "${WORK}/changed-files"/*.delta "${WORK}/changed-files/WriteRight-Lite.dmg"; do
  # One byte in the middle is turned into its opposite, same length. (A fixed value would leave the
  # file as it was whenever the byte already had that value: one build in 256.)
  SIZE="$(stat -f %z "$f")"
  WAS="$(xxd -s "$(( SIZE / 2 ))" -l 1 -p "$f")"
  printf "\\x$(printf '%02x' "$(( 0x${WAS} ^ 0xff ))")" | dd of="$f" bs=1 seek="$(( SIZE / 2 ))" conv=notrunc 2>/dev/null
  if cmp -s "$f" "${WORK}/good/$(basename "$f")"; then
    say "ERROR: the test did not manage to change $(basename "$f")"
    exit 1
  fi
done
serve "${WORK}/changed-files"
scenario "8. A download that was changed after signing" old 0 0 install
wait_for 90 "failed (" && pass "refused: $(update_log | grep -F 'failed (' | tail -1 | cut -c1-110)" || fail "no refusal; log: $(update_log | tr '\n' ';')"
expect_not_updated "$OLD_BUILD"

# 9 -------------------------------------------------------------------------------------------
serve "${WORK}/serve-old"
scenario "9. An older version is offered" new 0 0 install
wait_for 30 "up to date" && pass "ignored: the copy says it is up to date" || fail "no answer; log: $(update_log | tr '\n' ';')"
expect_not_updated "$NEW_BUILD"

# 10 ------------------------------------------------------------------------------------------
# Another program can write into WriteRight's settings. A feed address put there must not be used.
serve "${WORK}/good"
PLANTED_FEED="http://127.0.0.1:${PORT}/planted/appcast-lite.xml"
scenario "10. A feed address planted in the settings" old 1 0
PLANTED_FEED=""
wait_for 30 "available ${NEW_VERSION}" && pass "the check still used the app's own address" || fail "no \"available\"; log: $(update_log | tr '\n' ';')"
[[ "$(requests planted)" == 0 ]] && pass "the planted address was never asked" || fail "the planted address was asked $(requests planted) times"

# 11 ------------------------------------------------------------------------------------------
# The everyday case: the copy looked not long ago, a new version has come out since, and nobody
# presses anything. An hour is not waited for: the last check is put 59 minutes back. Up to 1.3.2
# the next look was a day away, which this test did not see.
PLANTED_LAST_CHECK="$(date -u -v-59M '+%Y-%m-%d %H:%M:%S +0000')"
scenario "11. The next look comes by itself, an hour after the last one" old 1 1
PLANTED_LAST_CHECK=""
sleep 15
[[ "$(requests '')" == 0 ]] && pass "it does not look again before the hour is over" || fail "it looked before the hour was over"
expect_updated 300
update_log | grep -qF "quiet start, version ${NEW_VERSION}" \
  && pass "found, installed and reopened without anybody pressing anything" || fail "not a quiet restart; log: $(update_log | tr '\n' ';')"

# 12 ------------------------------------------------------------------------------------------
PLANTED_LAST_CHECK="$(date -u '+%Y-%m-%d %H:%M:%S +0000')"
scenario "12. The Check button when updates install automatically" old 1 1 check
PLANTED_LAST_CHECK=""
expect_updated 120

# 13 ------------------------------------------------------------------------------------------
say ""
say "13. What the copy sent with its requests"
if grep -q ' GET /' "${WORK}/http.log" && ! grep ' GET /' "${WORK}/http.log" | grep -q ' GET /[^ ]*?'; then
  pass "no request carried a system profile or any other parameters"
else
  fail "a request carried parameters: $(grep ' GET /[^ ]*?' "${WORK}/http.log" | head -1)"
fi
AGENTS="$(sed -n 's/.* | agent=\(.*\) | language=.*/\1/p' "${WORK}/http.log" | sort -u)"
if [[ -n "$AGENTS" ]] && ! printf '%s\n' "$AGENTS" | grep -qvE '^WriteRight/[0-9.]+ Sparkle/[0-9.]+$'; then
  pass "it names itself as: $(printf '%s' "$AGENTS" | tr '\n' ';')"
else
  fail "unexpected User-Agent: $(printf '%s' "$AGENTS" | tr '\n' ';')"
fi
LANGUAGES="$(sed -n 's/.* | language=\(.*\) | headers=.*/\1/p' "${WORK}/http.log" | sort -u | tr '\n' ';')"
[[ "$LANGUAGES" == "en;" ]] && pass "the languages set on this Mac were not sent (every copy sends \"en\")" || fail "languages sent: ${LANGUAGES}"
HEADERS="$(sed -n 's/.* | headers=//p' "${WORK}/http.log" | tr ',' '\n' | sort -u | tr '\n' ' ')"
UNEXPECTED="$(printf '%s' "$HEADERS" | tr ' ' '\n' | grep -vxE 'accept|accept-encoding|accept-language|cache-control|connection|host|user-agent|if-modified-since|if-none-match|range|if-range|pragma|priority' || true)"
[[ -z "$UNEXPECTED" ]] && pass "headers sent: ${HEADERS}" || fail "unexpected headers: ${UNEXPECTED}"

say ""
if [[ "$FAILED" == 0 ]]; then
  say "ALL UPDATE TESTS PASSED"
else
  say "SOME UPDATE TESTS FAILED (logs in ${WORK})"
fi
exit "$FAILED"
