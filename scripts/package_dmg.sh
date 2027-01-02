#!/usr/bin/env bash
set -euo pipefail

export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="WriteRight"
# A test copy is packaged under a sub-identifier (com.yaniverel.writeright.<name>): it then keeps its
# settings, models and server record apart from the installed app.
BUNDLE_ID="${WRITERIGHT_BUNDLE_ID:-com.yaniverel.writeright}"
APP_VERSION="${WRITERIGHT_VERSION:-1.3.9}"
# The build number is what the updater compares. It must go up with every release.
APP_BUILD="${WRITERIGHT_BUILD:-15}"
# The oldest macOS the app runs on. The model runtime is built for it from source
# (scripts/build_llama_runtime.sh), the app's Info.plist states it, and packaging stops if anything
# inside the app was built for a newer macOS (scripts/check_min_macos.sh).
MIN_MACOS="${WRITERIGHT_MIN_MACOS:-26.0}"

# The model in WriteRight.dmg: the one of the two that Sources/WriteRightCore/LargerModelPlan.swift names. The
# app trusts the models trained for it by what is in the file, so an older or a newer file would work, but
# less well, and nobody would notice: only the one whose checksum is entered in
# Sources/WriteRightCore/MeasuredModel.swift is packed (scripts/enter_model.sh enters it), and before it is
# entered nothing is built, the Lite app neither: it has to know which file to download.
# WRITERIGHT_ANY_MODEL=1 is for tests: it packs any file, under the name that file has.
BUNDLE_MODEL_NAME="$("${ROOT_DIR}/scripts/enter_model.sh" --name)" || exit 1
BUNDLE_MODEL_SHA256=""
if [[ "${WRITERIGHT_ANY_MODEL:-0}" != "1" ]]; then
  BUNDLE_MODEL_SHA256="$("${ROOT_DIR}/scripts/enter_model.sh" --checksum)" || exit 1
fi

# In-app updates. The two apps read different feeds, so each is updated with its own kind:
#   WriteRight.dmg       -> ${UPDATE_FEED_BASE}/appcast.xml
#   WriteRight-Lite.dmg  -> ${UPDATE_FEED_BASE}/appcast-lite.xml
# The public key below belongs to the private key that scripts/publish_release.sh signs updates with
# (kept in the login keychain of the release machine, see README "Releasing"). An app only installs
# an update that this key has signed. Anyone who publishes builds of their own must replace the feed
# address, the key and the bundle identifier.
UPDATE_FEED_BASE="${WRITERIGHT_FEED_BASE:-https://github.com/YanivErel-code/writeright/releases/latest/download}"
UPDATE_PUBLIC_KEY="${WRITERIGHT_UPDATE_KEY-nZStEKA+5EH+24n2AUvI60O+6/hXuc01ouTQYdvH4HA=}"
INSTALL_PATH="/Applications/${APP_NAME}.app"
# Both folders are emptied by this script. The update test builds into folders of its own.
DIST_DIR="${WRITERIGHT_DIST_DIR:-${ROOT_DIR}/dist}"
STAGE_DIR="${WRITERIGHT_STAGE_DIR:-${ROOT_DIR}/.build/dmg_stage}"
ICON_BUILD_DIR="${ROOT_DIR}/.build/icon_gen"
ICONSET_DIR="${ICON_BUILD_DIR}/AppIcon.iconset"
ICNS_PATH="${ICON_BUILD_DIR}/AppIcon.icns"

# Public DMG signing: use Developer ID Application if available (notarization-ready), otherwise ad-hoc (-)
# so personal Apple Development email addresses are never embedded in distributed DMGs.
DEV_ID_CERT="$(security find-identity -v -p codesigning | awk '/Developer ID Application:/ {print $2; exit}')"
APPLE_DEV_CERT="$(security find-identity -v -p codesigning | awk '/Apple Development:/ {print $2; exit}')"
DIST_SIGN_ID="${WRITERIGHT_SIGN_ID:-${DEV_ID_CERT:--}}"
LOCAL_SIGN_ID="${WRITERIGHT_LOCAL_SIGN_ID:-${WRITERIGHT_SIGN_ID:-${DEV_ID_CERT:-${APPLE_DEV_CERT:--}}}}"

# The updater is built in when the app is signed with a Developer ID. A self-signed build is made
# without it (the reason is in Package.swift).
WITH_UPDATER=0
SPARKLE_FRAMEWORK="${ROOT_DIR}/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"

# True when the identity (a certificate hash or a name) is a Developer ID Application certificate.
is_developer_id() {
  [[ "$1" != "-" ]] || return 1
  local IDENTITIES LINE
  IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  while IFS= read -r LINE; do
    if [[ "$LINE" == *"$1"* && "$LINE" == *"Developer ID Application:"* ]]; then
      return 0
    fi
  done <<< "$IDENTITIES"
  return 1
}

# sign_one <identity> <target> <always|identified>
#
# always: signed with the hardened runtime in every build, ad-hoc ones included.
#   The executable that holds the Accessibility permission: without the hardened runtime macOS
#   honours DYLD_INSERT_LIBRARIES, so any local process could load its own code into WriteRight and
#   read keystrokes under WriteRight's permission.
#   The model runtime: every sentence that is proofread passes through it. It is one program that
#   loads nothing but macOS's own libraries, so the hardened runtime costs it nothing.
# identified: the hardened runtime whenever the file is signed by a real identity.
#   The updater's files: an ad-hoc signature has no Team ID, and library validation would then
#   refuse to load them. (An ad-hoc build has no updater for that reason, see Package.swift.)
sign_one() {
  local IDENTITY="$1"
  local TARGET="$2"
  local KIND="$3"
  local ARGS=(--force)
  if [[ "$KIND" == "always" || "$IDENTITY" != "-" ]]; then
    ARGS+=(--options runtime)
  fi
  if is_developer_id "$IDENTITY"; then
    ARGS+=(--timestamp)
  fi
  codesign "${ARGS[@]}" --sign "$IDENTITY" "$TARGET"
}

sign_app_bundle() {
  local APP_TARGET="$1"
  local IDENTITY="$2"
  echo "    Signing ${APP_TARGET} inside-out with ${IDENTITY}..."
  # Whatever programs and libraries the model runtime is made of (today one: llama-server).
  local f
  while IFS= read -r -d '' f; do
    [[ "$(file -b "$f")" == *"Mach-O"* ]] || continue
    sign_one "$IDENTITY" "$f" always
  done < <(find "${APP_TARGET}/Contents/Runtime" -type f -print0)
  # The updater framework, innermost first: its two helpers, then the framework around them.
  local SPARKLE="${APP_TARGET}/Contents/Frameworks/Sparkle.framework"
  if [[ -d "$SPARKLE" ]]; then
    sign_one "$IDENTITY" "${SPARKLE}/Versions/B/Autoupdate" identified
    sign_one "$IDENTITY" "${SPARKLE}/Versions/B/Updater.app" identified
    sign_one "$IDENTITY" "$SPARKLE" identified
  fi
  sign_one "$IDENTITY" "${APP_TARGET}/Contents/MacOS/${APP_NAME}" always
  sign_one "$IDENTITY" "$APP_TARGET" always
  codesign --verify --deep --strict --verbose=2 "$APP_TARGET"
  # (Read into a variable first: `codesign | grep -q` under `pipefail` fails when grep exits early.)
  local SIGN_INFO
  SIGN_INFO="$(codesign -dv "$APP_TARGET" 2>&1 || true)"
  if [[ ! "$SIGN_INFO" =~ flags=[^[:space:]]*runtime ]]; then
    echo "ERROR: ${APP_TARGET} is not signed with the hardened runtime." >&2
    exit 1
  fi
}

BUNDLE_MODEL="${1:-${WRITERIGHT_BUNDLE_MODEL:-}}"
if [[ -z "$BUNDLE_MODEL" && -f "$HOME/Library/Application Support/WriteRight/models/${BUNDLE_MODEL_NAME}" ]]; then
  BUNDLE_MODEL="$HOME/Library/Application Support/WriteRight/models/${BUNDLE_MODEL_NAME}"
fi
if [[ -n "$BUNDLE_MODEL" && "${WRITERIGHT_LITE_ONLY:-0}" != "1" && "${WRITERIGHT_ANY_MODEL:-0}" != "1" ]]; then
  if [[ ! -f "$BUNDLE_MODEL" ]]; then
    echo "ERROR: there is no model file ${BUNDLE_MODEL}." >&2
    exit 1
  fi
  if [[ "$(shasum -a 256 "$BUNDLE_MODEL" | cut -d' ' -f1)" != "$BUNDLE_MODEL_SHA256" ]]; then
    echo "ERROR: ${BUNDLE_MODEL} is not the model this version was measured with." >&2
    echo "       Its checksum must start with ${BUNDLE_MODEL_SHA256:0:16}. To pack it all the same: WRITERIGHT_ANY_MODEL=1" >&2
    exit 1
  fi
fi

cd "$ROOT_DIR"

if is_developer_id "$DIST_SIGN_ID"; then
  WITH_UPDATER=1
  # A leftover from a manual `WRITERIGHT_NO_UPDATER=1 swift build` must not reach this build.
  unset WRITERIGHT_NO_UPDATER
  if [[ ! "$UPDATE_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
    echo "ERROR: no valid update key. Set UPDATE_PUBLIC_KEY in this script (see README \"Releasing\")." >&2
    exit 1
  fi
  if [[ "$UPDATE_FEED_BASE" != https://* && "${WRITERIGHT_ALLOW_LOCAL_FEED:-0}" != "1" ]]; then
    echo "ERROR: the update feed must be an https address." >&2
    exit 1
  fi
else
  export WRITERIGHT_NO_UPDATER=1
fi

echo "==> Building ${APP_NAME} ${APP_VERSION} (${APP_BUILD}), Release, $([[ "$WITH_UPDATER" == "1" ]] && echo "with the updater" || echo "without the updater (self-signed)")..."
# --disable-keychain: fetching the public Sparkle package needs no saved sign-in, and the lookup
# stops an unattended build with a keychain question.
swift build -c release --disable-keychain
BIN_PATH="${ROOT_DIR}/.build/release/${APP_NAME}"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "ERROR: Built binary not found at $BIN_PATH" >&2
  exit 1
fi
# What was built must be what is about to be packaged: an app that ships the updater but was
# compiled without it (or the other way round) could never update itself.
LINKED_LIBRARIES="$(otool -L "$BIN_PATH")"
if [[ "$WITH_UPDATER" == "1" && "$LINKED_LIBRARIES" != *"Sparkle.framework"* ]]; then
  echo "ERROR: this build is meant to have the updater, but the binary was compiled without it." >&2
  exit 1
fi
if [[ "$WITH_UPDATER" != "1" && "$LINKED_LIBRARIES" == *"Sparkle.framework"* ]]; then
  echo "ERROR: this build is meant to have no updater, but the binary was compiled with it." >&2
  exit 1
fi

# The model runtime, built from source for MIN_MACOS. Built once: later runs reuse it.
RUNTIME_BUILD_DIR="$(WRITERIGHT_MIN_MACOS="$MIN_MACOS" "${ROOT_DIR}/scripts/build_llama_runtime.sh")"
if [[ ! -x "${RUNTIME_BUILD_DIR}/Runtime/llama-server" || ! -f "${RUNTIME_BUILD_DIR}/RUNTIME_INFO.txt" ]]; then
  echo "ERROR: scripts/build_llama_runtime.sh left no runtime in \"${RUNTIME_BUILD_DIR}\"." >&2
  exit 1
fi
# runtime_info <name>: one line of what the runtime build wrote down about itself.
runtime_info() {
  sed -n "s/^$1: //p" "${RUNTIME_BUILD_DIR}/RUNTIME_INFO.txt"
}

echo "==> Generating AppIcon.icns..."
rm -rf "$ICON_BUILD_DIR"
mkdir -p "$ICONSET_DIR"

# The icon is drawn by scripts/make_icon.swift. It writes eight PNGs, not the usual ten: the reason
# is at the top of that file.
swift "${ROOT_DIR}/scripts/make_icon.swift" "$ICONSET_DIR"

iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"

assemble_app() {
  local APP_OUT="$1"
  local MODEL_TO_EMBED="${2:-}"

  rm -rf "$APP_OUT"
  mkdir -p "${APP_OUT}/Contents/MacOS" \
           "${APP_OUT}/Contents/Resources" \
           "${APP_OUT}/Contents/Runtime"

  cp "$BIN_PATH" "${APP_OUT}/Contents/MacOS/${APP_NAME}"
  chmod +x "${APP_OUT}/Contents/MacOS/${APP_NAME}"

  # Where the app looks for libraries: the system's Swift libraries and its own Frameworks folder,
  # nothing else. The build adds folders of the build machine, which would never exist on another
  # Mac and would put the builder's folder names into a public file.
  local EXE="${APP_OUT}/Contents/MacOS/${APP_NAME}"
  local RPATH
  while IFS= read -r RPATH; do
    [[ -z "$RPATH" || "$RPATH" == "/usr/lib/swift" ]] && continue
    install_name_tool -delete_rpath "$RPATH" "$EXE" 2>/dev/null
  done < <(otool -l "$EXE" | awk '$1 == "cmd" && $2 == "LC_RPATH" { getline; getline; print $2 }')

  if [[ "$WITH_UPDATER" == "1" ]]; then
    if [[ ! -d "$SPARKLE_FRAMEWORK" ]]; then
      echo "ERROR: ${SPARKLE_FRAMEWORK} is missing (it is fetched by swift build)." >&2
      exit 1
    fi
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$EXE" 2>/dev/null
    mkdir -p "${APP_OUT}/Contents/Frameworks"
    ditto "$SPARKLE_FRAMEWORK" "${APP_OUT}/Contents/Frameworks/Sparkle.framework"
    # Not needed in an app: files for building against the framework, and the two XPC services,
    # which are only used by sandboxed apps.
    local SPARKLE_OUT="${APP_OUT}/Contents/Frameworks/Sparkle.framework"
    rm -rf "${SPARKLE_OUT}/Versions/B/XPCServices" "${SPARKLE_OUT}/XPCServices" \
           "${SPARKLE_OUT}/Versions/B/Headers" "${SPARKLE_OUT}/Headers" \
           "${SPARKLE_OUT}/Versions/B/PrivateHeaders" "${SPARKLE_OUT}/PrivateHeaders" \
           "${SPARKLE_OUT}/Versions/B/Modules" "${SPARKLE_OUT}/Modules"
    cp "${ROOT_DIR}/.build/artifacts/sparkle/Sparkle/LICENSE" "${APP_OUT}/Contents/Resources/Sparkle-LICENSE.txt"
  fi
  cp "$ICNS_PATH" "${APP_OUT}/Contents/Resources/AppIcon.icns"
  # Licence and notice files are required in every distributed build: the Apache License of the model
  # (section 4), the Gemma Terms of Use (section 3.1) of the earlier ones, which the app still works
  # with, and the MIT licences of the bundled runtime all require them.
  for required in LICENSE NOTICE MODEL.md licenses/QWEN3_LICENSE.txt licenses/GEMMA_TERMS_OF_USE.txt; do
    if [[ ! -f "${ROOT_DIR}/${required}" ]]; then
      echo "ERROR: ${required} is missing; refusing to build a distributable app without it." >&2
      exit 1
    fi
  done
  cp "${ROOT_DIR}/LICENSE" "${APP_OUT}/Contents/Resources/LICENSE"
  cp "${ROOT_DIR}/NOTICE" "${APP_OUT}/Contents/Resources/NOTICE"
  cp "${ROOT_DIR}/MODEL.md" "${APP_OUT}/Contents/Resources/MODEL.md"
  mkdir -p "${APP_OUT}/Contents/Resources/licenses"
  cp "${ROOT_DIR}/licenses/"*.txt "${APP_OUT}/Contents/Resources/licenses/"
  if [[ -f "${APP_OUT}/Contents/Resources/Sparkle-LICENSE.txt" ]]; then
    # The licence of the exact Sparkle release that is inside this app, next to the others.
    mv "${APP_OUT}/Contents/Resources/Sparkle-LICENSE.txt" "${APP_OUT}/Contents/Resources/licenses/Sparkle-LICENSE.txt"
  fi

  if [[ -n "$MODEL_TO_EMBED" && -f "$MODEL_TO_EMBED" ]]; then
    # The checked file under the name the app knows, whatever it is called on this Mac
    local MODEL_NAME="$BUNDLE_MODEL_NAME"
    [[ -n "$BUNDLE_MODEL_SHA256" ]] || MODEL_NAME="$(basename "$MODEL_TO_EMBED")"
    echo "    Embedding model ${MODEL_NAME}..."
    cp "$MODEL_TO_EMBED" "${APP_OUT}/Contents/Resources/${MODEL_NAME}"
  fi

  cat > "${APP_OUT}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${APP_BUILD}</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_MACOS}</string>
    <key>LSUIElement</key>
    <true/>
    <key>LSMultipleInstancesProhibited</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Designed and built by Yaniv Erel</string>
    <key>NSAccessibilityUsageDescription</key>
    <string>WriteRight needs Accessibility access to fix typos and grammar across your apps and Terminal.</string>
</dict>
</plist>
PLIST

  if [[ "$WITH_UPDATER" == "1" ]]; then
    local PLIST="${APP_OUT}/Contents/Info.plist"
    local FEED_NAME="appcast-lite.xml"
    [[ -n "$MODEL_TO_EMBED" ]] && FEED_NAME="appcast.xml"
    plutil -insert SUFeedURL -string "${UPDATE_FEED_BASE}/${FEED_NAME}" "$PLIST"
    plutil -insert SUPublicEDKey -string "$UPDATE_PUBLIC_KEY" "$PLIST"
    # A download is checked against the key above before it is unpacked, and the feed itself must
    # carry a signature of that key as well.
    plutil -insert SUVerifyUpdateBeforeExtraction -bool YES "$PLIST"
    plutil -insert SURequireSignedFeed -bool YES "$PLIST"
    # Nothing about the Mac is sent with a check. Whether and how often WriteRight looks for a new
    # version is asked in the app; there is no default that connects anywhere.
    plutil -insert SUEnableSystemProfiling -bool NO "$PLIST"
    # Once an hour, the shortest time Sparkle allows. A check by hand starts the hour again.
    plutil -insert SUScheduledCheckInterval -integer 3600 "$PLIST"
    if [[ "${WRITERIGHT_ALLOW_LOCAL_FEED:-0}" == "1" ]]; then
      # Only for the update test, which serves a feed from this Mac.
      plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$PLIST"
    fi
  fi

  echo "    Bundling the model runtime (llama.cpp $(runtime_info "llama.cpp"), ggml $(runtime_info "ggml"), built for macOS $(runtime_info "deployment target") or later)..."
  ditto "${RUNTIME_BUILD_DIR}/Runtime" "${APP_OUT}/Contents/Runtime"

  # Nothing in the runtime may point outside the app: it loads macOS's own libraries (and, should
  # it ever have libraries of its own again, those next to it), and names no folder of Homebrew or
  # /usr/local, where another program's files could be picked up on a developer's Mac.
  local RUNTIME_FILE LINKED RUNTIME_FILES=0
  while IFS= read -r -d '' RUNTIME_FILE; do
    [[ "$(file -b "$RUNTIME_FILE")" == *"Mach-O"* ]] || continue
    RUNTIME_FILES=$((RUNTIME_FILES + 1))
    while IFS= read -r LINKED; do
      case "$LINKED" in
        /usr/lib/*|/System/*|@rpath/*|@loader_path/*|@executable_path/*) ;;
        *)
          echo "ERROR: ${RUNTIME_FILE#"${APP_OUT}/"} would load ${LINKED}, which is neither part of macOS nor inside the app." >&2
          exit 1
          ;;
      esac
    done < <(otool -L "$RUNTIME_FILE" | tail -n +2 | awk '{print $1}'; otool -l "$RUNTIME_FILE" | awk '$1 == "cmd" { rpath = ($2 == "LC_RPATH") } rpath && $1 == "path" { print $2 }')
    if LC_ALL=C grep -qaF -e "/opt/homebrew" -e "/usr/local" "$RUNTIME_FILE"; then
      echo "ERROR: ${RUNTIME_FILE#"${APP_OUT}/"} names a folder of Homebrew or /usr/local." >&2
      exit 1
    fi
  done < <(find "${APP_OUT}/Contents/Runtime" -type f -print0)
  if [[ "$RUNTIME_FILES" == "0" || ! -x "${APP_OUT}/Contents/Runtime/llama-server" ]]; then
    echo "ERROR: no llama-server in ${APP_OUT}/Contents/Runtime." >&2
    exit 1
  fi
  echo "    Verified ${RUNTIME_FILES} runtime file(s): nothing is loaded from outside macOS and the app."

  # The licence of each component, as it came with the sources the runtime was built from, and the
  # exact versions, so the notices always match what is actually inside the app.
  cp "${RUNTIME_BUILD_DIR}/licenses/"*.txt "${APP_OUT}/Contents/Resources/licenses/"
  for required in llama.cpp-LICENSE.txt ggml-LICENSE.txt THIRD_PARTY_VERSIONS.txt; do
    if [[ ! -s "${APP_OUT}/Contents/Resources/licenses/${required}" ]]; then
      echo "ERROR: the runtime build left no ${required}; refusing to bundle the runtime without it." >&2
      exit 1
    fi
  done

  # llama.cpp contains third-party code of its own (vendored libraries). Their notices are kept in
  # the repository for one llama.cpp version: refuse to ship them with another.
  local BUNDLED_LLAMA
  BUNDLED_LLAMA="$(runtime_info "llama.cpp")"
  if ! grep -qF "Prepared for llama.cpp ${BUNDLED_LLAMA} " "${APP_OUT}/Contents/Resources/licenses/llama.cpp-THIRD-PARTY-NOTICES.txt" 2>/dev/null; then
    echo "ERROR: licenses/llama.cpp-THIRD-PARTY-NOTICES.txt is missing or was written for another version than the bundled llama.cpp ${BUNDLED_LLAMA}. Run ./scripts/update_llama_notices.py v${BUNDLED_LLAMA}, read the result and commit it." >&2
    exit 1
  fi
  echo "    Bundled licences for: llama.cpp ${BUNDLED_LLAMA}, ggml $(runtime_info "ggml")"

  # The app promises MIN_MACOS in its Info.plist. Everything in it must keep that promise: the
  # executable, the runtime, the updater framework and its helpers.
  "${ROOT_DIR}/scripts/check_min_macos.sh" "$APP_OUT" "$MIN_MACOS"

  # Record what this build was made from, so a download can be tied to a commit and a model file.
  {
    echo "WriteRight build"
    echo "commit: $(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || echo unknown)$([[ -n "$(git -C "$ROOT_DIR" status --porcelain 2>/dev/null)" ]] && echo ' (with uncommitted changes)')"
    echo "version: ${APP_VERSION} (${APP_BUILD})"
    echo "minimum macOS: ${MIN_MACOS}"
    echo "updater: $([[ "$WITH_UPDATER" == "1" ]] && echo "Sparkle $(defaults read "${APP_OUT}/Contents/Frameworks/Sparkle.framework/Versions/B/Resources/Info" CFBundleShortVersionString 2>/dev/null || echo unknown)" || echo none)"
    for model in "${APP_OUT}/Contents/Resources/"*.gguf; do
      [[ -f "$model" ]] && echo "model: $(basename "$model") sha256 $(shasum -a 256 "$model" | awk '{print $1}')"
    done
    echo "runtime: llama.cpp $(runtime_info "llama.cpp") and ggml $(runtime_info "ggml"), built from source (scripts/build_llama_runtime.sh)"
    echo "runtime deployment target: macOS $(runtime_info "deployment target")"
    echo "runtime source: $(runtime_info "llama.cpp source") sha256 $(runtime_info "llama.cpp source sha256")"
    echo "runtime source: $(runtime_info "ggml source") sha256 $(runtime_info "ggml source sha256")"
    echo "runtime built with: $(runtime_info "compiler"), SDK $(runtime_info "sdk"), cmake $(runtime_info "cmake")"
    echo "runtime llama-server: sha256 $(runtime_info "llama-server sha256") (as built, before it was signed)"
  } > "${APP_OUT}/Contents/Resources/BUILD_INFO.txt"

  sign_app_bundle "$APP_OUT" "$DIST_SIGN_ID"
}

notarize_and_staple_dmg() {
  local DMG_OUT="$1"
  if ! is_developer_id "$DIST_SIGN_ID"; then
    return 0
  fi

  echo "    Signing ${DMG_OUT} with Developer ID Application..."
  codesign --force --timestamp --sign "$DIST_SIGN_ID" "$DMG_OUT"

  if [[ "${WRITERIGHT_SKIP_NOTARIZE:-0}" == "1" ]]; then
    echo "    Skipping notarization (WRITERIGHT_SKIP_NOTARIZE=1)."
    return 0
  fi

  local NOTARY_PROFILE="${WRITERIGHT_NOTARY_PROFILE:-WriteRightNotary}"
  local NOTARIZED=0

  if [[ -n "${WRITERIGHT_ASC_KEY_PATH:-}" && -n "${WRITERIGHT_ASC_KEY_ID:-}" && -n "${WRITERIGHT_ASC_ISSUER_ID:-}" ]]; then
    echo "    Submitting ${DMG_OUT} to Apple notarytool (App Store Connect API Key)..."
    xcrun notarytool submit "$DMG_OUT" \
      --key "$WRITERIGHT_ASC_KEY_PATH" \
      --key-id "$WRITERIGHT_ASC_KEY_ID" \
      --issuer "$WRITERIGHT_ASC_ISSUER_ID" \
      --wait
    NOTARIZED=1
  elif xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "    Submitting ${DMG_OUT} to Apple notarytool (keychain profile: ${NOTARY_PROFILE})..."
    xcrun notarytool submit "$DMG_OUT" \
      --keychain-profile "$NOTARY_PROFILE" \
      --wait
    NOTARIZED=1
  else
    echo "    Note: Developer ID signed, but no notarytool credentials found."
    echo "          Store credentials once with:"
    echo "          xcrun notarytool store-credentials \"${NOTARY_PROFILE}\" --key <path/to/AuthKey.p8> --key-id <KEY_ID> --issuer <ISSUER_ID>"
    return 0
  fi

  if [[ "$NOTARIZED" == "1" ]]; then
    echo "    Stapling & validating notarization ticket on ${DMG_OUT}..."
    xcrun stapler staple "$DMG_OUT"
    xcrun stapler validate "$DMG_OUT"
    spctl -a -t open --context context:primary-signature -vv "$DMG_OUT" || true
  fi
}

create_dmg() {
  local APP_SRC="$1"
  local DMG_OUT="$2"
  local VOL_NAME="$3"
  local TMP_STAGE="${STAGE_DIR}/${VOL_NAME}"

  rm -rf "$TMP_STAGE" "$DMG_OUT"
  mkdir -p "$TMP_STAGE" "$DIST_DIR"
  cp -R "$APP_SRC" "${TMP_STAGE}/${APP_NAME}.app"
  ln -s /Applications "${TMP_STAGE}/Applications"

  hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$TMP_STAGE" \
    -ov \
    -format UDZO \
    "$DMG_OUT" >/dev/null

  hdiutil verify "$DMG_OUT" >/dev/null
  notarize_and_staple_dmg "$DMG_OUT"
  ls -lh "$DMG_OUT"
}

rm -rf "$STAGE_DIR" "$DIST_DIR"
mkdir -p "$STAGE_DIR" "$DIST_DIR"

echo "==> 1) Building Lite standalone app & dist/WriteRight-Lite.dmg (about 10 MB)..."
LITE_APP="${STAGE_DIR}/Lite/${APP_NAME}.app"
mkdir -p "$(dirname "$LITE_APP")"
assemble_app "$LITE_APP" ""
create_dmg "$LITE_APP" "${DIST_DIR}/WriteRight-Lite.dmg" "WriteRight-Lite"

if [[ "${WRITERIGHT_LITE_ONLY:-0}" == "1" ]]; then
  echo "==> Lite only (WRITERIGHT_LITE_ONLY=1): skipping the offline bundle DMG."
  APP_TO_INSTALL="$LITE_APP"
elif [[ -n "$BUNDLE_MODEL" && -f "$BUNDLE_MODEL" ]]; then
  echo "==> 2) Building All-in-One Offline app & dist/WriteRight.dmg (bundling $(basename "$BUNDLE_MODEL"))..."
  FULL_APP="${STAGE_DIR}/Full/${APP_NAME}.app"
  mkdir -p "$(dirname "$FULL_APP")"
  assemble_app "$FULL_APP" "$BUNDLE_MODEL"
  create_dmg "$FULL_APP" "${DIST_DIR}/WriteRight.dmg" "WriteRight"
  APP_TO_INSTALL="$FULL_APP"
else
  echo "==> Note: No ${BUNDLE_MODEL_NAME} found; skipping offline bundle DMG and installing Lite app."
  APP_TO_INSTALL="$LITE_APP"
fi

cp "${APP_TO_INSTALL}/Contents/Resources/BUILD_INFO.txt" "${DIST_DIR}/BUILD_INFO.txt"
(cd "$DIST_DIR" && shasum -a 256 *.dmg > SHA256SUMS.txt && echo "==> SHA-256 of the DMGs:" && cat SHA256SUMS.txt)

# Building never touches the installed app. Installing is a separate, explicit step.
if [[ "${WRITERIGHT_INSTALL:-0}" != "1" ]]; then
  echo "==> Done! DMGs are in ${DIST_DIR}/."
  echo "    To also replace ${INSTALL_PATH} with this build and launch it: WRITERIGHT_INSTALL=1 $0"
  exit 0
fi

echo "==> 3) Installing ${APP_NAME}.app to ${INSTALL_PATH}..."
if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
  pkill -TERM -x "$APP_NAME" || true
  for _ in {1..20}; do
    pgrep -x "$APP_NAME" >/dev/null 2>&1 || break
    sleep 0.15
  done
  pkill -KILL -x "$APP_NAME" 2>/dev/null || true
fi

# Stop a model server left behind by the installed app. Only that exact binary is signalled, never
# "whatever is listening on a port".
pkill -TERM -f "^${INSTALL_PATH}/Contents/Runtime/llama-server " 2>/dev/null || true
sleep 0.5

rm -rf "$INSTALL_PATH"
cp -R "$APP_TO_INSTALL" "$INSTALL_PATH"
if [[ "$LOCAL_SIGN_ID" != "$DIST_SIGN_ID" ]]; then
  sign_app_bundle "$INSTALL_PATH" "$LOCAL_SIGN_ID"
else
  codesign --verify --deep --strict --verbose=2 "$INSTALL_PATH"
fi

echo "==> Launching ${INSTALL_PATH}..."
open "$INSTALL_PATH"
echo "==> Done! Standalone DMGs in ${DIST_DIR}/ and installed at ${INSTALL_PATH}."
