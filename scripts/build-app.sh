#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DiskLens"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
RULES_RES_DIR="$RES_DIR/rules"
ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"

mkdir -p "$ICONSET_DIR"

echo "1. Building release binary for DiskLensApp..."
cd "$ROOT_DIR"
swift build -c release --product DiskLensApp

BIN_PATH="$(swift build -c release --show-bin-path)/DiskLensApp"
if [ ! -f "$BIN_PATH" ]; then
  echo "Error: DiskLensApp binary not found at $BIN_PATH"
  exit 1
fi

echo "2. Generating AppIcon.icns..."
ICON_GEN_SWIFT="$(mktemp).swift"
cat <<'SWIFT' > "$ICON_GEN_SWIFT"
import Foundation
import AppKit

let outDir = CommandLine.arguments[1]
let sizes: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for entry in sizes {
    let s = CGFloat(entry.px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: entry.px,
        pixelsHigh: entry.px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: 0, y: 0, width: s, height: s)
    let inset = s * 0.06
    let bgRect = rect.insetBy(dx: inset, dy: inset)
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: s * 0.22, yRadius: s * 0.22)

    if let grad = NSGradient(
        starting: NSColor(calibratedRed: 0.145, green: 0.149, blue: 0.173, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.075, green: 0.075, blue: 0.086, alpha: 1.0)
    ) {
        grad.draw(in: bgPath, angle: -90)
    } else {
        NSColor(calibratedRed: 0.094, green: 0.094, blue: 0.106, alpha: 1.0).setFill()
        bgPath.fill()
    }

    NSColor(calibratedWhite: 1.0, alpha: 0.12).setStroke()
    bgPath.lineWidth = max(1.0, s * 0.012)
    bgPath.stroke()

    func drawPlatter(centerY: CGFloat, fillColor: NSColor, strokeColor: NSColor, lineWidth: CGFloat) {
        let w = s * 0.531
        let h = s * 0.203
        let platterRect = NSRect(x: s * 0.5 - w * 0.5, y: centerY - h * 0.5, width: w, height: h)
        let path = NSBezierPath(ovalIn: platterRect)
        fillColor.setFill()
        path.fill()
        strokeColor.setStroke()
        path.lineWidth = lineWidth
        path.stroke()
    }

    // Bottom platter (blue)
    drawPlatter(
        centerY: s * 0.344,
        fillColor: NSColor(calibratedRed: 0.231, green: 0.510, blue: 0.965, alpha: 0.28),
        strokeColor: NSColor(calibratedRed: 0.376, green: 0.647, blue: 0.980, alpha: 1.0),
        lineWidth: max(1.0, s * 0.020)
    )

    // Middle platter (teal)
    drawPlatter(
        centerY: s * 0.492,
        fillColor: NSColor(calibratedRed: 0.078, green: 0.722, blue: 0.651, alpha: 0.32),
        strokeColor: NSColor(calibratedRed: 0.176, green: 0.831, blue: 0.749, alpha: 1.0),
        lineWidth: max(1.0, s * 0.020)
    )

    // Top platter (white)
    drawPlatter(
        centerY: s * 0.641,
        fillColor: NSColor(calibratedRed: 0.973, green: 0.980, blue: 0.988, alpha: 0.92),
        strokeColor: NSColor.white,
        lineWidth: max(1.0, s * 0.016)
    )

    // Spindle center oval
    let spW = s * 0.156
    let spH = s * 0.059
    let spRect = NSRect(x: s * 0.5 - spW * 0.5, y: s * 0.641 - spH * 0.5, width: spW, height: spH)
    NSColor(calibratedRed: 0.094, green: 0.094, blue: 0.106, alpha: 1.0).setFill()
    NSBezierPath(ovalIn: spRect).fill()

    NSGraphicsContext.restoreGraphicsState()
    let png = rep.representation(using: .png, properties: [:])!
    try png.write(to: URL(fileURLWithPath: "\(outDir)/\(entry.name)"))
}
SWIFT

swift "$ICON_GEN_SWIFT" "$ICONSET_DIR"
rm -f "$ICON_GEN_SWIFT"

echo "3. Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RULES_RES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/DiskLensApp"
chmod +x "$MACOS_DIR/DiskLensApp"
cp "$ROOT_DIR/rules/v1-registry.json" "$RULES_RES_DIR/v1-registry.json"
iconutil -c icns "$ICONSET_DIR" -o "$RES_DIR/AppIcon.icns"
rm -rf "$(dirname "$ICONSET_DIR")"

cat <<'PLIST' > "$CONTENTS/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>DiskLensApp</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.disklens.app</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>DiskLens</string>
  <key>CFBundleDisplayName</key>
  <string>DiskLens</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.6.0</string>
  <key>CFBundleVersion</key>
  <string>8</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

echo "4. Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --verbose=2 "$APP_BUNDLE"

echo "Built native macOS app: $APP_BUNDLE"
