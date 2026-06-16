import AppKit
import Foundation

let iconsetPath = CommandLine.arguments.dropFirst().first ?? "Assets/AppIcon.iconset"
let iconsetURL = URL(fileURLWithPath: iconsetPath)

try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let iconSizes: [(name: String, pixels: Int)] = [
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

func drawIcon(size: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw CocoaError(.fileWriteUnknown)
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    defer { NSGraphicsContext.restoreGraphicsState() }

    let scale = CGFloat(size) / 1024.0
    let canvas = NSRect(x: 0, y: 0, width: CGFloat(size), height: CGFloat(size))
    NSGraphicsContext.current?.imageInterpolation = .high
    NSColor.clear.setFill()
    canvas.fill()

    let background = NSBezierPath(roundedRect: canvas.insetBy(dx: 58 * scale, dy: 58 * scale), xRadius: 210 * scale, yRadius: 210 * scale)
    NSGradient(colors: [
        NSColor(calibratedRed: 0.07, green: 0.12, blue: 0.18, alpha: 1.0),
        NSColor(calibratedRed: 0.13, green: 0.35, blue: 0.58, alpha: 1.0)
    ])?.draw(in: background, angle: 315)

    NSColor(calibratedWhite: 0.0, alpha: 0.18).setFill()
    let shadow = NSBezierPath(roundedRect: NSRect(x: 262 * scale, y: 142 * scale, width: 548 * scale, height: 722 * scale), xRadius: 54 * scale, yRadius: 54 * scale)
    shadow.fill()

    let pageRect = NSRect(x: 226 * scale, y: 182 * scale, width: 548 * scale, height: 722 * scale)
    let page = NSBezierPath(roundedRect: pageRect, xRadius: 54 * scale, yRadius: 54 * scale)
    NSColor.white.setFill()
    page.fill()

    NSColor(calibratedWhite: 0.0, alpha: 0.12).setStroke()
    page.lineWidth = 10 * scale
    page.stroke()

    let fold = NSBezierPath()
    fold.move(to: NSPoint(x: pageRect.maxX - 170 * scale, y: pageRect.maxY))
    fold.line(to: NSPoint(x: pageRect.maxX, y: pageRect.maxY - 170 * scale))
    fold.line(to: NSPoint(x: pageRect.maxX - 170 * scale, y: pageRect.maxY - 170 * scale))
    fold.close()
    NSColor(calibratedRed: 0.88, green: 0.93, blue: 0.98, alpha: 1.0).setFill()
    fold.fill()

    NSColor(calibratedRed: 0.16, green: 0.44, blue: 0.72, alpha: 0.22).setFill()
    for index in 0..<3 {
        let line = NSBezierPath(roundedRect: NSRect(
            x: pageRect.minX + 92 * scale,
            y: pageRect.maxY - CGFloat(278 + index * 88) * scale,
            width: CGFloat(index == 1 ? 342 : 300) * scale,
            height: 28 * scale
        ), xRadius: 14 * scale, yRadius: 14 * scale)
        line.fill()
    }

    let badgeRect = NSRect(x: 120 * scale, y: 130 * scale, width: 580 * scale, height: 246 * scale)
    let badge = NSBezierPath(roundedRect: badgeRect, xRadius: 64 * scale, yRadius: 64 * scale)
    NSColor(calibratedRed: 0.93, green: 0.11, blue: 0.17, alpha: 1.0).setFill()
    badge.fill()

    NSColor(calibratedWhite: 0.0, alpha: 0.12).setStroke()
    badge.lineWidth = 8 * scale
    badge.stroke()

    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 150 * scale, weight: .black),
        .foregroundColor: NSColor.white,
        .paragraphStyle: paragraph,
        .kern: -2 * scale
    ]
    ("PDF" as NSString).draw(in: badgeRect.offsetBy(dx: 0, dy: 30 * scale), withAttributes: attributes)

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }

    return png
}

for iconSize in iconSizes {
    let data = try drawIcon(size: iconSize.pixels)
    try data.write(to: iconsetURL.appendingPathComponent(iconSize.name), options: .atomic)
}

print("Wrote \(iconSizes.count) icon images to \(iconsetURL.path)")
