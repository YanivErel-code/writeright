#!/usr/bin/env bash
set -euo pipefail

export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="WriteRight"
# A test copy is packaged under a sub-identifier (com.yaniverel.writeright.<name>): it then keeps its
# settings, models and server record apart from the installed app.
BUNDLE_ID="${WRITERIGHT_BUNDLE_ID:-com.yaniverel.writeright}"
APP_VERSION="${WRITERIGHT_VERSION:-1.2.0}"
# The build number is what the updater compares. It must go up with every release.
APP_BUILD="${WRITERIGHT_BUILD:-4}"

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

# sign_one <identity> <target> <main|runtime>
#
# The executable that holds the Accessibility permission is ALWAYS signed with the hardened runtime,
# ad-hoc builds included. Without it macOS honours DYLD_INSERT_LIBRARIES, so any local process could
# load its own code into WriteRight and read keystrokes under WriteRight's permission.
# The bundled llama.cpp files get the hardened runtime whenever they are signed by a real identity;
# an ad-hoc signature has no Team ID, and library validation would then refuse to load them.
sign_one() {
  local IDENTITY="$1"
  local TARGET="$2"
  local KIND="$3"
  local ARGS=(--force)
  if [[ "$KIND" == "main" || "$IDENTITY" != "-" ]]; then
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
  for f in "${APP_TARGET}/Contents/Runtime/"*.so "${APP_TARGET}/Contents/Runtime/lib/"*.dylib "${APP_TARGET}/Contents/Runtime/llama-server"; do
    sign_one "$IDENTITY" "$f" runtime
  done
  # The updater framework, innermost first: its two helpers, then the framework around them.
  local SPARKLE="${APP_TARGET}/Contents/Frameworks/Sparkle.framework"
  if [[ -d "$SPARKLE" ]]; then
    sign_one "$IDENTITY" "${SPARKLE}/Versions/B/Autoupdate" runtime
    sign_one "$IDENTITY" "${SPARKLE}/Versions/B/Updater.app" runtime
    sign_one "$IDENTITY" "$SPARKLE" runtime
  fi
  sign_one "$IDENTITY" "${APP_TARGET}/Contents/MacOS/${APP_NAME}" main
  sign_one "$IDENTITY" "$APP_TARGET" main
  codesign --verify --deep --strict --verbose=2 "$APP_TARGET"
  # (Read into a variable first: `codesign | grep -q` under `pipefail` fails when grep exits early.)
  local SIGN_INFO
  SIGN_INFO="$(codesign -dv "$APP_TARGET" 2>&1 || true)"
  if [[ ! "$SIGN_INFO" =~ flags=[^[:space:]]*runtime ]]; then
    echo "ERROR: ${APP_TARGET} is not signed with the hardened runtime." >&2
    exit 1
  fi
}

# Locate fine-tuned 270M GEC GGUF to bundle in the All-in-One offline DMG
BUNDLE_MODEL="${1:-${WRITERIGHT_BUNDLE_MODEL:-}}"
if [[ -z "$BUNDLE_MODEL" ]]; then
  for candidate in \
    "$HOME/Library/Application Support/WriteRight/models/writeright-gemma3-270m-gec-Q4_K_M.gguf" \
    "$HOME/Library/Application Support/WriteRight/models/writeright-gemma3-270m-gec-Q8_0.gguf"; do
    if [[ -f "$candidate" ]]; then
      BUNDLE_MODEL="$candidate"
      break
    fi
  done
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

echo "==> Generating AppIcon.icns..."
rm -rf "$ICON_BUILD_DIR"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import CoreGraphics

let outDir = CommandLine.arguments[1]

func drawIcon(pixelSize: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    let s = CGFloat(pixelSize)
    let inset = s * 0.06
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.22
    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let colors = [
        CGColor(red: 0.04, green: 0.56, blue: 0.36, alpha: 1.0),
        CGColor(red: 0.09, green: 0.78, blue: 0.50, alpha: 1.0)
    ] as CFArray
    let space = CGColorSpaceCreateDeviceRGB()
    if let grad = CGGradient(colorsSpace: space, colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: s, y: s), options: [])
    }
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(1, s * 0.014))
    ctx.strokePath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.98))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(s * 0.095)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: s * 0.27, y: s * 0.49))
    ctx.addLine(to: CGPoint(x: s * 0.44, y: s * 0.32))
    ctx.addLine(to: CGPoint(x: s * 0.74, y: s * 0.66))
    ctx.strokePath()

    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
    let dotR = s * 0.055
    ctx.fillEllipse(in: CGRect(x: s * 0.28 - dotR, y: s * 0.72 - dotR, width: dotR * 2, height: dotR * 2))
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let entries: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in entries {
    let rep = drawIcon(pixelSize: px)
    let data = rep.representation(using: .png, properties: [:])!
    let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    try! data.write(to: url)
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"

assemble_app() {
  local APP_OUT="$1"
  local MODEL_TO_EMBED="${2:-}"

  rm -rf "$APP_OUT"
  mkdir -p "${APP_OUT}/Contents/MacOS" \
           "${APP_OUT}/Contents/Resources" \
           "${APP_OUT}/Contents/Runtime/lib"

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
  # Licence and notice files are required in every distributed build: the Gemma Terms of Use
  # (Section 3.1) and the MIT / Apache licences of the bundled runtime all require them.
  for required in LICENSE NOTICE licenses/GEMMA_TERMS_OF_USE.txt; do
    if [[ ! -f "${ROOT_DIR}/${required}" ]]; then
      echo "ERROR: ${required} is missing; refusing to build a distributable app without it." >&2
      exit 1
    fi
  done
  cp "${ROOT_DIR}/LICENSE" "${APP_OUT}/Contents/Resources/LICENSE"
  cp "${ROOT_DIR}/NOTICE" "${APP_OUT}/Contents/Resources/NOTICE"
  mkdir -p "${APP_OUT}/Contents/Resources/licenses"
  cp "${ROOT_DIR}/licenses/"*.txt "${APP_OUT}/Contents/Resources/licenses/"
  if [[ -f "${APP_OUT}/Contents/Resources/Sparkle-LICENSE.txt" ]]; then
    # The licence of the exact Sparkle release that is inside this app, next to the others.
    mv "${APP_OUT}/Contents/Resources/Sparkle-LICENSE.txt" "${APP_OUT}/Contents/Resources/licenses/Sparkle-LICENSE.txt"
  fi

  if [[ -n "$MODEL_TO_EMBED" && -f "$MODEL_TO_EMBED" ]]; then
    echo "    Embedding model $(basename "$MODEL_TO_EMBED")..."
    cp "$MODEL_TO_EMBED" "${APP_OUT}/Contents/Resources/$(basename "$MODEL_TO_EMBED")"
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
    <string>15.0</string>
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
    plutil -insert SUScheduledCheckInterval -integer 86400 "$PLIST"
    if [[ "${WRITERIGHT_ALLOW_LOCAL_FEED:-0}" == "1" ]]; then
      # Only for the update test, which serves a feed from this Mac.
      plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$PLIST"
    fi
  fi

  echo "    Bundling self-contained llama-server + Metal/CPU backends (zero Homebrew deps)..."
  python3 - "$APP_OUT" <<'PY'
import os, re, shutil, subprocess, sys
from pathlib import Path

app_out = Path(sys.argv[1])
runtime_dir = app_out / "Contents" / "Runtime"
lib_dir = runtime_dir / "lib"

llama_bin_src = Path(os.path.realpath("/opt/homebrew/bin/llama-server"))
llama_lib_dir = llama_bin_src.parent.parent / "lib"
ggml_libexec = Path(os.path.realpath("/opt/homebrew/opt/ggml/libexec"))
search_dirs = [
    llama_lib_dir,
    Path("/opt/homebrew/opt/ggml/lib"),
    Path("/opt/homebrew/opt/libomp/lib"),
    Path("/opt/homebrew/opt/openssl@4/lib"),
    Path("/opt/homebrew/lib"),
]

bundled_sources: list[Path] = [llama_bin_src]

llama_dst = runtime_dir / "llama-server"
shutil.copy2(llama_bin_src, llama_dst)
os.chmod(llama_dst, 0o755)

backend_files = []
for so in sorted(ggml_libexec.glob("*.so")):
    dst = runtime_dir / so.name
    bundled_sources.append(so.resolve())
    shutil.copy2(so.resolve(), dst)
    os.chmod(dst, 0o755)
    backend_files.append(dst)

def otool_deps(path: Path) -> list[str]:
    out = subprocess.check_output(["otool", "-L", str(path)], text=True)
    deps = []
    for line in out.splitlines()[1:]:
        dep = line.strip().split(" ", 1)[0]
        if dep:
            deps.append(dep)
    return deps

def is_system(dep: str) -> bool:
    return dep.startswith("/System/") or dep.startswith("/usr/lib/")

def find_source_dylib(dep: str) -> Path:
    if os.path.isabs(dep) and os.path.exists(dep):
        return Path(os.path.realpath(dep))
    base = os.path.basename(dep)
    for d in search_dirs:
        cand = d / base
        if cand.exists():
            return Path(os.path.realpath(cand))
    raise FileNotFoundError(f"Could not locate dylib {dep} in {search_dirs}")

# Recursively copy all non-system dylibs into Contents/Runtime/lib/
copied_libs: dict[str, Path] = {}
queue: list[Path] = [llama_dst] + backend_files

while queue:
    cur = queue.pop(0)
    for dep in otool_deps(cur):
        if is_system(dep):
            continue
        base = os.path.basename(dep)
        if base == cur.name:
            continue
        if base not in copied_libs:
            src = find_source_dylib(dep)
            dst = lib_dir / base
            bundled_sources.append(src)
            shutil.copy2(src, dst)
            os.chmod(dst, 0o755)
            copied_libs[base] = dst
            queue.append(dst)

def get_rpaths(path: Path) -> list[str]:
    out = subprocess.check_output(["otool", "-l", str(path)], text=True)
    rpaths = []
    lines = out.splitlines()
    for i, ln in enumerate(lines):
        if "cmd LC_RPATH" in ln and i + 2 < len(lines):
            m = lines[i + 2].strip()
            if m.startswith("path "):
                rpaths.append(m.split(" ")[1])
    return rpaths

def rewrite_macho(path: Path, is_dylib: bool, desired_rpaths: list[str]):
    # Strip any Homebrew rpaths first
    for rp in get_rpaths(path):
        if "/opt/homebrew" in rp or "/usr/local" in rp:
            subprocess.run(["install_name_tool", "-delete_rpath", rp, str(path)], check=False, stderr=subprocess.DEVNULL)
    existing = set(get_rpaths(path))
    for rp in desired_rpaths:
        if rp not in existing:
            subprocess.run(["install_name_tool", "-add_rpath", rp, str(path)], check=True)
    if is_dylib:
        subprocess.run(["install_name_tool", "-id", f"@rpath/{path.name}", str(path)], check=True)
    for dep in otool_deps(path):
        if is_system(dep):
            continue
        base = os.path.basename(dep)
        if base == path.name:
            continue
        target = f"@rpath/{base}"
        if dep != target:
            subprocess.run(["install_name_tool", "-change", dep, target, str(path)], check=True)

rewrite_macho(llama_dst, is_dylib=False, desired_rpaths=["@executable_path/lib"])
for lib_path in copied_libs.values():
    rewrite_macho(lib_path, is_dylib=True, desired_rpaths=["@loader_path"])
for so_path in backend_files:
    rewrite_macho(so_path, is_dylib=True, desired_rpaths=["@loader_path/lib", "@loader_path"])

# Neutralize any compiled-in Homebrew GGML_BACKEND_DIR cstring in libggml*.dylib so
# Hardened Runtime never attempts to dlopen unsigned Homebrew backends on developer Macs.
for ggml_lib in sorted(lib_dir.glob("libggml*.dylib")):
    raw = ggml_lib.read_bytes()
    patched = re.sub(
        rb"/(?:opt/homebrew|usr/local)/Cellar/ggml/[^/\x00]+/libexec",
        lambda m: (b"/var/empty/ggml-bundled" + b"_" * 64)[:len(m.group(0))],
        raw,
    )
    if patched != raw:
        ggml_lib.write_bytes(patched)
    assert b"/opt/homebrew" not in ggml_lib.read_bytes(), f"Leaked /opt/homebrew string in {ggml_lib}"

# Strict verification: ZERO /opt/homebrew or /usr/local paths anywhere in Runtime/
all_binaries = [llama_dst] + list(copied_libs.values()) + backend_files
for b in all_binaries:
    for dep in otool_deps(b):
        assert "/opt/homebrew" not in dep and "/usr/local" not in dep, f"Leaked non-portable dep in {b}: {dep}"
    for rp in get_rpaths(b):
        assert "/opt/homebrew" not in rp and "/usr/local" not in rp, f"Leaked non-portable rpath in {b}: {rp}"

print(f"    Verified {len(all_binaries)} runtime binaries/libs/backends — ZERO Homebrew dependencies!")

# Ship the licence of every Homebrew keg a bundled binary came from, and record the exact versions,
# so the notices always match what is actually inside the app.
licenses_dir = app_out / "Contents" / "Resources" / "licenses"
licenses_dir.mkdir(parents=True, exist_ok=True)
kegs: dict[str, Path] = {}
for src in bundled_sources:
    parts = src.parts
    if "Cellar" in parts:
        i = parts.index("Cellar")
        if i + 2 < len(parts):
            kegs[parts[i + 1]] = Path(*parts[: i + 3])
    else:
        raise SystemExit(f"Bundled binary {src} does not come from a Homebrew keg; add its licence by hand.")

version_lines = []
for formula, keg in sorted(kegs.items()):
    candidates = sorted(
        p for p in keg.iterdir()
        if p.is_file() and p.name.upper().split(".")[0] in ("LICENSE", "LICENCE", "COPYING")
    )
    if not candidates:
        raise SystemExit(f"No licence file found in {keg}; refusing to bundle {formula} without it.")
    shutil.copy2(candidates[0], licenses_dir / f"{formula}-LICENSE.txt")
    version_lines.append(f"{formula} {keg.name}")

# llama.cpp contains third-party code of its own (vendored libraries, the web interface). Their
# notices are kept in the repository for one llama.cpp version: refuse to ship them with another.
notices = licenses_dir / "llama.cpp-THIRD-PARTY-NOTICES.txt"
if "llama.cpp" in kegs:
    bundled_llama = kegs["llama.cpp"].name.split("_")[0]
    if not notices.is_file() or f"Prepared for llama.cpp {bundled_llama} " not in notices.read_text(encoding="utf-8"):
        raise SystemExit(
            f"licenses/llama.cpp-THIRD-PARTY-NOTICES.txt is missing or was written for another version "
            f"than the bundled llama.cpp {bundled_llama}. Run ./scripts/update_llama_notices.py "
            f"v{bundled_llama}, read the result and commit it."
        )

llama_version = subprocess.run(
    [str(llama_bin_src), "--version"], capture_output=True, text=True
)
version_text = (llama_version.stdout + llama_version.stderr).strip().splitlines()
(licenses_dir / "THIRD_PARTY_VERSIONS.txt").write_text(
    "Runtime components bundled in this build (from Homebrew):\n"
    + "\n".join(version_lines)
    + "\n\nllama-server reports:\n"
    + "\n".join(version_text[:2])
    + "\n"
)
print(f"    Bundled licences for: {', '.join(version_lines)}")
PY

  # The bundled llama.cpp files come from Homebrew bottles, which are built for the macOS version of
  # the build machine. Declare the newest requirement among everything bundled, so an older Mac says
  # "requires macOS N" instead of starting the app and then failing to start the model.
  local RUNTIME_MIN
  RUNTIME_MIN="$(
    for f in "${APP_OUT}/Contents/MacOS/${APP_NAME}" "${APP_OUT}/Contents/Runtime/llama-server" \
             "${APP_OUT}/Contents/Runtime/"*.so "${APP_OUT}/Contents/Runtime/lib/"*.dylib; do
      xcrun vtool -show-build "$f" 2>/dev/null | awk '$1 == "minos" {print $2}'
    done | sort -t. -k1,1n -k2,2n | tail -1
  )"
  if [[ -n "$RUNTIME_MIN" ]]; then
    plutil -replace LSMinimumSystemVersion -string "$RUNTIME_MIN" "${APP_OUT}/Contents/Info.plist"
    echo "    Minimum macOS for this build: ${RUNTIME_MIN} (newest requirement among the bundled binaries)"
  fi

  # Record what this build was made from, so a download can be tied to a commit and a model file.
  {
    echo "WriteRight build"
    echo "commit: $(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null || echo unknown)$([[ -n "$(git -C "$ROOT_DIR" status --porcelain 2>/dev/null)" ]] && echo ' (with uncommitted changes)')"
    echo "version: ${APP_VERSION} (${APP_BUILD})"
    echo "minimum macOS: ${RUNTIME_MIN:-unknown}"
    echo "updater: $([[ "$WITH_UPDATER" == "1" ]] && echo "Sparkle $(defaults read "${APP_OUT}/Contents/Frameworks/Sparkle.framework/Versions/B/Resources/Info" CFBundleShortVersionString 2>/dev/null || echo unknown)" || echo none)"
    for model in "${APP_OUT}/Contents/Resources/"*.gguf; do
      [[ -f "$model" ]] && echo "model: $(basename "$model") sha256 $(shasum -a 256 "$model" | awk '{print $1}')"
    done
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

echo "==> 1) Building Lite standalone app & dist/WriteRight-Lite.dmg (~15-20 MB)..."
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
  echo "==> Note: No fine-tuned 270M GGUF found yet; skipping offline bundle DMG and installing Lite app."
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
