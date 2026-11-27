#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="RightCmd"
BUNDLE_ID="dev.local.rightcmd"
VERSION="${VERSION:-1.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-2}"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

echo "==> Building release binary..."
cd "$ROOT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "ERROR: Release binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# Work around SwiftPM swiftbuild writing the deployment target (14.0) into LC_BUILD_VERSION.sdk.
# Linking against the real macOS SDK version is required for macOS 26/27 Liquid Glass adoption.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
if [[ -n "$SDK_VERSION" ]] && command -v vtool >/dev/null 2>&1; then
  echo "==> Patching Mach-O LC_BUILD_VERSION sdk to $SDK_VERSION (minos 14.0)..."
  vtool -set-build-version macos 14.0 "$SDK_VERSION" -replace \
    -output "$APP_BUNDLE/Contents/MacOS/$APP_NAME" \
    "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
fi

# Generate a macOS Squircle + Liquid Glass styled app icon (.icns) using AppKit + CoreGraphics + iconutil.
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import CoreGraphics
import Foundation

/// Builds an Apple-style continuous-curvature squircle path inside `rect`.
func continuousSquirclePath(in rect: CGRect, cornerRatio: CGFloat = 0.2237) -> CGPath {
    let w = rect.width
    let h = rect.height
    let r = min(w, h) * cornerRatio
    // Continuous-corner control offsets matching Apple's superellipse curvature.
    let c1 = r * 1.52866
    let c2 = r * 1.08849
    let c3 = r * 0.86841
    let c4 = r * 0.63149
    let c5 = r * 0.37282
    let c6 = r * 0.16906
    let c7 = r * 0.07491

    let minX = rect.minX
    let maxX = rect.maxX
    let minY = rect.minY
    let maxY = rect.maxY

    let path = CGMutablePath()
    // Start on top edge before top-right corner
    path.move(to: CGPoint(x: maxX - c1, y: maxY))
    path.addCurve(
        to: CGPoint(x: maxX - c4, y: maxY - c7),
        control1: CGPoint(x: maxX - c2, y: maxY),
        control2: CGPoint(x: maxX - c3, y: maxY)
    )
    path.addCurve(
        to: CGPoint(x: maxX - c7, y: maxY - c4),
        control1: CGPoint(x: maxX - c5, y: maxY - c6),
        control2: CGPoint(x: maxX - c6, y: maxY - c5)
    )
    path.addCurve(
        to: CGPoint(x: maxX, y: maxY - c1),
        control1: CGPoint(x: maxX, y: maxY - c3),
        control2: CGPoint(x: maxX, y: maxY - c2)
    )

    // Right edge -> bottom-right corner
    path.addLine(to: CGPoint(x: maxX, y: minY + c1))
    path.addCurve(
        to: CGPoint(x: maxX - c7, y: minY + c4),
        control1: CGPoint(x: maxX, y: minY + c2),
        control2: CGPoint(x: maxX, y: minY + c3)
    )
    path.addCurve(
        to: CGPoint(x: maxX - c4, y: minY + c7),
        control1: CGPoint(x: maxX - c6, y: minY + c5),
        control2: CGPoint(x: maxX - c5, y: minY + c6)
    )
    path.addCurve(
        to: CGPoint(x: maxX - c1, y: minY),
        control1: CGPoint(x: maxX - c3, y: minY),
        control2: CGPoint(x: maxX - c2, y: minY)
    )

    // Bottom edge -> bottom-left corner
    path.addLine(to: CGPoint(x: minX + c1, y: minY))
    path.addCurve(
        to: CGPoint(x: minX + c4, y: minY + c7),
        control1: CGPoint(x: minX + c2, y: minY),
        control2: CGPoint(x: minX + c3, y: minY)
    )
    path.addCurve(
        to: CGPoint(x: minX + c7, y: minY + c4),
        control1: CGPoint(x: minX + c5, y: minY + c6),
        control2: CGPoint(x: minX + c6, y: minY + c5)
    )
    path.addCurve(
        to: CGPoint(x: minX, y: minY + c1),
        control1: CGPoint(x: minX, y: minY + c3),
        control2: CGPoint(x: minX, y: minY + c2)
    )

    // Left edge -> top-left corner
    path.addLine(to: CGPoint(x: minX, y: maxY - c1))
    path.addCurve(
        to: CGPoint(x: minX + c7, y: maxY - c4),
        control1: CGPoint(x: minX, y: maxY - c2),
        control2: CGPoint(x: minX, y: maxY - c3)
    )
    path.addCurve(
        to: CGPoint(x: minX + c4, y: maxY - c7),
        control1: CGPoint(x: minX + c6, y: maxY - c5),
        control2: CGPoint(x: minX + c5, y: maxY - c6)
    )
    path.addCurve(
        to: CGPoint(x: minX + c1, y: maxY),
        control1: CGPoint(x: minX + c3, y: maxY),
        control2: CGPoint(x: minX + c2, y: maxY)
    )

    path.closeSubpath()
    return path
}

let outDir = CommandLine.arguments[1]
let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
let specs: [(String, Int)] = [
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

for (name, px) in specs {
    let size = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Standard macOS 1024px icon grid: 824x824 squircle centered with 100px safe margin.
    let inset = size * (100.0 / 1024.0)
    let cardRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let squircle = continuousSquirclePath(in: cardRect)

    // 1. Subtle ambient drop shadow within safe margin
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -size * 0.018),
        blur: size * 0.036,
        color: CGColor(colorSpace: colorSpace, components: [0.02, 0.06, 0.18, 0.34])
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.10, 0.32, 0.86, 1.0])!)
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Layered luminous cobalt-to-indigo background inside squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let baseGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(colorSpace: colorSpace, components: [0.15, 0.56, 0.98, 1.0])!,
            CGColor(colorSpace: colorSpace, components: [0.14, 0.36, 0.90, 1.0])!,
            CGColor(colorSpace: colorSpace, components: [0.22, 0.18, 0.72, 1.0])!
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(
        baseGradient,
        start: CGPoint(x: cardRect.minX + cardRect.width * 0.18, y: cardRect.maxY),
        end: CGPoint(x: cardRect.maxX - cardRect.width * 0.18, y: cardRect.minY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // 3. Soft top-left Liquid Glass specular sheen
    let sheenCenter = CGPoint(x: cardRect.minX + cardRect.width * 0.28, y: cardRect.maxY - cardRect.height * 0.14)
    let sheenGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.36])!,
            CGColor(colorSpace: colorSpace, components: [0.75, 0.90, 1.0, 0.10])!,
            CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.0])!
        ] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    ctx.drawRadialGradient(
        sheenGradient,
        startCenter: sheenCenter,
        startRadius: 0,
        endCenter: sheenCenter,
        endRadius: cardRect.width * 0.70,
        options: []
    )

    // 4. Concentric translucent inner glass keycap plaque
    let plaqueInset = cardRect.width * 0.115
    let plaqueRect = cardRect.insetBy(dx: plaqueInset, dy: plaqueInset)
    let outerRadius = cardRect.width * 0.2237
    let concentricRatio = max(0.10, (outerRadius - plaqueInset) / plaqueRect.width)
    let plaquePath = continuousSquirclePath(in: plaqueRect, cornerRatio: concentricRatio)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -size * 0.012),
        blur: size * 0.030,
        color: CGColor(colorSpace: colorSpace, components: [0.04, 0.08, 0.28, 0.34])
    )
    ctx.addPath(plaquePath)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.12])!)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(plaquePath)
    ctx.clip()
    let plaqueGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.28])!,
            CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.08])!,
            CGColor(colorSpace: colorSpace, components: [0.85, 0.93, 1.0, 0.15])!
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        plaqueGradient,
        start: CGPoint(x: plaqueRect.midX, y: plaqueRect.maxY),
        end: CGPoint(x: plaqueRect.midX, y: plaqueRect.minY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    // Even inner specular rim clipped cleanly inside the plaque
    ctx.addPath(plaquePath)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.40])!)
    ctx.setLineWidth(max(1.5, size * 0.020))
    ctx.strokePath()
    ctx.restoreGState()

    // 5. Even outer specular glass edge rim (clipped to squircle so stroke stays strictly inside)
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.34])!)
    ctx.setLineWidth(max(1.5, size * 0.022))
    ctx.strokePath()

    // 6. Crisp foreground "R⌘" emblem with soft elevation shadow
    let label = "R⌘" as NSString
    let font = NSFont.systemFont(ofSize: size * 0.30, weight: .bold)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(calibratedRed: 0.05, green: 0.10, blue: 0.32, alpha: 0.34)
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.011)
    shadow.shadowBlurRadius = size * 0.022
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white,
        .shadow: shadow
    ]
    let textSize = label.size(withAttributes: attrs)
    let textRect = NSRect(
        x: (size - textSize.width) / 2,
        y: (size - textSize.height) / 2 - size * 0.005,
        width: textSize.width,
        height: textSize.height
    )
    label.draw(in: textRect, withAttributes: attrs)

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    let pngData = rep.representation(using: .png, properties: [:])!
    let dest = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    try! pngData.write(to: dest)
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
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
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "==> Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> Done: $APP_BUNDLE"
