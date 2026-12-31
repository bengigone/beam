#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
    echo "Usage: $0 <source-square-image> [output.icns]" >&2
    exit 1
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_IMG="$1"
OUT_ICNS="${2:-$ROOT_DIR/assets/AppIcon.icns}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

MASKED_PNG="$TMP_DIR/icon-1024.png"

# Render a standard macOS squircle-framed 1024x1024 icon (824px rounded tile + subtle rim & shadow)
# so Beam sits at the exact visual weight of native macOS apps in Finder, Dock, and System Settings.
swift - "$SRC_IMG" "$MASKED_PNG" <<'SWIFT'
import AppKit
import Foundation

let args = CommandLine.arguments
guard args.count >= 3, let src = NSImage(contentsOfFile: args[1]) else {
    fputs("Failed to load source image\n", stderr)
    exit(1)
}

let canvasSize = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvasSize,
    pixelsHigh: canvasSize,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
ctx.imageInterpolation = .high

let tileRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = NSBezierPath(roundedRect: tileRect, xRadius: 185, yRadius: 185)

// Subtle macOS drop shadow
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = 26
shadow.shadowOffset = NSSize(width: 0, height: -12)
NSGraphicsContext.saveGraphicsState()
shadow.set()
NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.09, alpha: 1.0).setFill()
tilePath.fill()
NSGraphicsContext.restoreGraphicsState()

// Clipped icon artwork
NSGraphicsContext.saveGraphicsState()
tilePath.addClip()
src.draw(in: tileRect, from: .zero, operation: .sourceOver, fraction: 1.0)
NSGraphicsContext.restoreGraphicsState()

// Subtle 2px glass rim highlight
NSColor.white.withAlphaComponent(0.18).setStroke()
tilePath.lineWidth = 3.0
tilePath.stroke()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: args[2]))
SWIFT

ICONSET="$TMP_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"

for spec in \
    "16 icon_16x16.png" \
    "32 icon_16x16@2x.png" \
    "32 icon_32x32.png" \
    "64 icon_32x32@2x.png" \
    "128 icon_128x128.png" \
    "256 icon_128x128@2x.png" \
    "256 icon_256x256.png" \
    "512 icon_256x256@2x.png" \
    "512 icon_512x512.png" \
    "1024 icon_512x512@2x.png"; do
    size="${spec%% *}"
    name="${spec#* }"
    sips -z "$size" "$size" "$MASKED_PNG" --out "$ICONSET/$name" >/dev/null
done

mkdir -p "$(dirname "$OUT_ICNS")"
iconutil -c icns "$ICONSET" -o "$OUT_ICNS"
echo "Generated $OUT_ICNS"
