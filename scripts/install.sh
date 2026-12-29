#!/usr/bin/env bash
set -euo pipefail

export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="WriteRight"
BUNDLE_ID="com.yaniverel.writeright"
INSTALL_PATH="/Applications/${APP_NAME}.app"
SIGN_ID="${WRITERIGHT_SIGN_ID:-$(security find-identity -v -p codesigning | awk '/Apple Development:/ {print $2; exit}')}"
SIGN_ID="${SIGN_ID:--}"
ICON_BUILD_DIR="${ROOT_DIR}/.build/icon_gen"
ICONSET_DIR="${ICON_BUILD_DIR}/AppIcon.iconset"
ICNS_PATH="${ICON_BUILD_DIR}/AppIcon.icns"

cd "$ROOT_DIR"

echo "==> Building ${APP_NAME} (Release)..."
swift build -c release

BIN_PATH="${ROOT_DIR}/.build/release/${APP_NAME}"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "ERROR: Built binary not found at $BIN_PATH" >&2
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

    // Emerald gradient background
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

    // Subtle inner highlight border
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(1, s * 0.014))
    ctx.strokePath()
    ctx.restoreGState()

    // Crisp white check-mark + sparkle motif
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

    // Small sparkle dot upper-left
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

echo "==> Stopping any running ${APP_NAME} instance..."
if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
  pkill -TERM -x "$APP_NAME" || true
  for _ in {1..20}; do
    pgrep -x "$APP_NAME" >/dev/null 2>&1 || break
    sleep 0.15
  done
  pkill -KILL -x "$APP_NAME" 2>/dev/null || true
fi

echo "==> Assembling ${INSTALL_PATH}..."
rm -rf "$INSTALL_PATH"
mkdir -p "${INSTALL_PATH}/Contents/MacOS" "${INSTALL_PATH}/Contents/Resources"

cp "$BIN_PATH" "${INSTALL_PATH}/Contents/MacOS/${APP_NAME}"
chmod +x "${INSTALL_PATH}/Contents/MacOS/${APP_NAME}"
cp "$ICNS_PATH" "${INSTALL_PATH}/Contents/Resources/AppIcon.icns"

cat > "${INSTALL_PATH}/Contents/Info.plist" <<PLIST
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
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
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

echo "==> Code signing ${INSTALL_PATH} with ${SIGN_ID}..."
codesign --force --deep --sign "$SIGN_ID" "$INSTALL_PATH"
codesign --verify --verbose=2 "$INSTALL_PATH"

echo "==> Launching ${INSTALL_PATH}..."
open "$INSTALL_PATH"

echo "==> Done! ${INSTALL_PATH} is installed and running."
