import AppKit
import Foundation

// Generates the Galaxy Control app icon at every macOS icon size.
// Usage: swift Scripts/generate_icon.swift

let outputDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("GalaxyControl/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

struct IconVariant {
    let filename: String
    let pixels: Int
}

let variants: [IconVariant] = [
    .init(filename: "icon_16x16.png", pixels: 16),
    .init(filename: "icon_16x16@2x.png", pixels: 32),
    .init(filename: "icon_32x32.png", pixels: 32),
    .init(filename: "icon_32x32@2x.png", pixels: 64),
    .init(filename: "icon_128x128.png", pixels: 128),
    .init(filename: "icon_128x128@2x.png", pixels: 256),
    .init(filename: "icon_256x256.png", pixels: 256),
    .init(filename: "icon_256x256@2x.png", pixels: 512),
    .init(filename: "icon_512x512.png", pixels: 512),
    .init(filename: "icon_512x512@2x.png", pixels: 1024)
]

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

func drawIcon(size: CGFloat, filename: String) {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size),
        pixelsHigh: Int(size),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return }

    bitmap.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.shouldAntialias = true

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let radius = size * 0.225
    let background = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    let gradient = NSGradient(
        colors: [
            color(0.035, 0.105, 0.160),
            color(0.045, 0.245, 0.290),
            color(0.045, 0.380, 0.410)
        ]
    )
    gradient?.draw(in: background, angle: -58)

    // A soft glow behind the device.
    let glowRect = NSRect(
        x: size * 0.18,
        y: size * 0.22,
        width: size * 0.64,
        height: size * 0.58
    )
    color(0.22, 0.78, 0.72, 0.12).setFill()
    NSBezierPath(ovalIn: glowRect).fill()

    // Orbit ring.
    NSGraphicsContext.saveGraphicsState()
    let orbit = NSAffineTransform()
    orbit.translateX(by: size * 0.5, yBy: size * 0.5)
    orbit.rotate(byDegrees: -18)
    orbit.translateX(by: -size * 0.5, yBy: -size * 0.5)
    orbit.concat()
    let orbitRect = NSRect(
        x: size * 0.115,
        y: size * 0.335,
        width: size * 0.77,
        height: size * 0.33
    )
    let orbitPath = NSBezierPath(ovalIn: orbitRect)
    orbitPath.lineWidth = max(1, size * 0.011)
    color(0.55, 0.93, 0.86, 0.55).setStroke()
    orbitPath.stroke()

    // Orbit dot.
    let dot = NSRect(
        x: size * 0.80,
        y: size * 0.435,
        width: size * 0.052,
        height: size * 0.052
    )
    color(0.70, 1.0, 0.94, 0.95).setFill()
    NSBezierPath(ovalIn: dot).fill()
    NSGraphicsContext.restoreGraphicsState()

    // Phone body.
    let phoneWidth = size * 0.34
    let phoneHeight = size * 0.56
    let phoneRect = NSRect(
        x: (size - phoneWidth) / 2,
        y: (size - phoneHeight) / 2 - size * 0.01,
        width: phoneWidth,
        height: phoneHeight
    )
    let phonePath = NSBezierPath(
        roundedRect: phoneRect,
        xRadius: size * 0.075,
        yRadius: size * 0.075
    )
    color(0.02, 0.08, 0.11, 0.85).setFill()
    phonePath.fill()
    phonePath.lineWidth = max(1, size * 0.018)
    color(0.88, 1.0, 0.99, 0.92).setStroke()
    phonePath.stroke()

    // Screen inset.
    let inset = size * 0.022
    let screenRect = phoneRect.insetBy(dx: inset, dy: inset)
    let screenPath = NSBezierPath(
        roundedRect: screenRect,
        xRadius: size * 0.06,
        yRadius: size * 0.06
    )
    let screenGradient = NSGradient(
        colors: [
            color(0.10, 0.48, 0.57, 0.95),
            color(0.07, 0.24, 0.34, 0.95)
        ]
    )
    screenGradient?.draw(in: screenPath, angle: -80)

    // Battery arc on the screen.
    let arcRect = NSRect(
        x: screenRect.midX - size * 0.075,
        y: screenRect.midY - size * 0.055,
        width: size * 0.15,
        height: size * 0.15
    )
    let arc = NSBezierPath()
    arc.appendArc(withCenter: NSPoint(x: arcRect.midX, y: arcRect.midY), radius: size * 0.075, startAngle: -90, endAngle: 210, clockwise: false)
    arc.lineWidth = max(1, size * 0.018)
    arc.lineCapStyle = .round
    color(0.72, 1.0, 0.93, 0.95).setStroke()
    arc.stroke()

    // Notch.
    let notchWidth = phoneWidth * 0.34
    let notchRect = NSRect(
        x: phoneRect.midX - notchWidth / 2,
        y: phoneRect.maxY - size * 0.045,
        width: notchWidth,
        height: size * 0.018
    )
    color(0.02, 0.08, 0.11, 0.9).setFill()
    NSBezierPath(roundedRect: notchRect, xRadius: size * 0.008, yRadius: size * 0.008).fill()

    // Small stars.
    for (x, y, r, a) in [
        (0.20, 0.24, 0.010, 0.55),
        (0.83, 0.78, 0.008, 0.45),
        (0.14, 0.68, 0.006, 0.35)
    ] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        let star = NSRect(x: size * x, y: size * y, width: size * r, height: size * r)
        color(0.85, 1.0, 0.98, a).setFill()
        NSBezierPath(ovalIn: star).fill()
    }

    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    if let data = bitmap.representation(using: .png, properties: [:]) {
        try? data.write(to: outputDirectory.appendingPathComponent(filename))
    }
}

for variant in variants {
    drawIcon(size: CGFloat(variant.pixels), filename: variant.filename)
}

// Contents.json for the app icon set.
let contents: [[String: String]] = [
    ["filename": "icon_16x16.png", "idiom": "mac", "scale": "1x", "size": "16x16"],
    ["filename": "icon_16x16@2x.png", "idiom": "mac", "scale": "2x", "size": "16x16"],
    ["filename": "icon_32x32.png", "idiom": "mac", "scale": "1x", "size": "32x32"],
    ["filename": "icon_32x32@2x.png", "idiom": "mac", "scale": "2x", "size": "32x32"],
    ["filename": "icon_128x128.png", "idiom": "mac", "scale": "1x", "size": "128x128"],
    ["filename": "icon_128x128@2x.png", "idiom": "mac", "scale": "2x", "size": "128x128"],
    ["filename": "icon_256x256.png", "idiom": "mac", "scale": "1x", "size": "256x256"],
    ["filename": "icon_256x256@2x.png", "idiom": "mac", "scale": "2x", "size": "256x256"],
    ["filename": "icon_512x512.png", "idiom": "mac", "scale": "1x", "size": "512x512"],
    ["filename": "icon_512x512@2x.png", "idiom": "mac", "scale": "2x", "size": "512x512"]
]

let json: [String: Any] = [
    "images": contents,
    "info": ["author": "xcode", "version": 1]
]
let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
try data.write(to: outputDirectory.appendingPathComponent("Contents.json"))

print("Generated \(variants.count) icon files in \(outputDirectory.path)")
