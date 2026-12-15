#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders a crisp macOS squircle AppIcon for DashBar into Resources/AppIcon.icns
let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("build/AppIcon.iconset", isDirectory: true)
let outDir = root.appendingPathComponent("Resources", isDirectory: true)
let outICNS = outDir.appendingPathComponent("AppIcon.icns")

try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func renderIcon(pixels: Int) -> Data {
    let size = CGFloat(pixels)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    let inset = size * 0.08
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = rect.width * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Drop shadow
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -size * 0.015), blur: size * 0.04, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    cg.addPath(squircle)
    cg.setFillColor(NSColor(red: 0.09, green: 0.11, blue: 0.18, alpha: 1).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle
    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()

    // Deep atmospheric gradient background
    let colors = [
        NSColor(red: 0.10, green: 0.13, blue: 0.24, alpha: 1).cgColor,
        NSColor(red: 0.06, green: 0.07, blue: 0.13, alpha: 1).cgColor
    ] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    cg.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: [])

    // Subtle blue radial glow behind bar & preview
    let glowColors = [
        NSColor(red: 0.42, green: 0.62, blue: 0.98, alpha: 0.36).cgColor,
        NSColor(red: 0.42, green: 0.62, blue: 0.98, alpha: 0.0).cgColor
    ] as CFArray
    let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0, 1])!
    cg.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.24),
        startRadius: 0,
        endCenter: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.24),
        endRadius: rect.width * 0.55,
        options: []
    )

    // Top taskbar strip inside the icon
    let barRect = CGRect(x: rect.minX + rect.width * 0.08, y: rect.maxY - rect.height * 0.28, width: rect.width * 0.84, height: rect.height * 0.16)
    let barPath = CGPath(roundedRect: barRect, cornerWidth: barRect.height * 0.35, cornerHeight: barRect.height * 0.35, transform: nil)
    cg.addPath(barPath)
    cg.setFillColor(NSColor.white.withAlphaComponent(0.16).cgColor)
    cg.fillPath()
    cg.addPath(barPath)
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.32).cgColor)
    cg.setLineWidth(max(1, size * 0.004))
    cg.strokePath()

    // App dots + active accent pill on the left of the bar
    let dotY = barRect.midY
    let dotSize = barRect.height * 0.44
    let appColors: [NSColor] = [
        NSColor(red: 0.48, green: 0.67, blue: 0.99, alpha: 1),
        NSColor(red: 0.36, green: 0.84, blue: 0.62, alpha: 1),
        NSColor(red: 0.98, green: 0.72, blue: 0.32, alpha: 1)
    ]
    for (idx, col) in appColors.enumerated() {
        let x = barRect.minX + barRect.height * 0.35 + CGFloat(idx) * (dotSize * 1.45)
        let appRect = CGRect(x: x, y: dotY - dotSize / 2, width: dotSize, height: dotSize)
        cg.addPath(CGPath(roundedRect: appRect, cornerWidth: dotSize * 0.28, cornerHeight: dotSize * 0.28, transform: nil))
        cg.setFillColor(col.cgColor)
        cg.fillPath()

        if idx == 0 {
            let lineRect = CGRect(x: x, y: barRect.minY + barRect.height * 0.1, width: dotSize, height: max(1.5, barRect.height * 0.1))
            cg.addPath(CGPath(roundedRect: lineRect, cornerWidth: lineRect.height / 2, cornerHeight: lineRect.height / 2, transform: nil))
            cg.setFillColor(NSColor(red: 0.55, green: 0.75, blue: 1.0, alpha: 1).cgColor)
            cg.fillPath()
        }
    }

    // Status pill on right of the bar
    let clockW = barRect.width * 0.22
    let clockH = barRect.height * 0.36
    let clockRect = CGRect(x: barRect.maxX - clockW - barRect.height * 0.32, y: dotY - clockH / 2, width: clockW, height: clockH)
    cg.addPath(CGPath(roundedRect: clockRect, cornerWidth: clockH / 2, cornerHeight: clockH / 2, transform: nil))
    cg.setFillColor(NSColor.white.withAlphaComponent(0.75).cgColor)
    cg.fillPath()

    // Floating window preview cards below the bar
    let previewY = rect.minY + rect.height * 0.16
    let cardH = rect.height * 0.42
    let cardW = rect.width * 0.38
    let gap = rect.width * 0.06
    let startX = rect.midX - cardW - gap / 2

    for i in 0..<2 {
        let cx = startX + CGFloat(i) * (cardW + gap)
        let cardRect = CGRect(x: cx, y: previewY, width: cardW, height: cardH)
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: rect.width * 0.045, cornerHeight: rect.width * 0.045, transform: nil)
        cg.addPath(cardPath)
        cg.setFillColor(NSColor.white.withAlphaComponent(i == 0 ? 0.18 : 0.11).cgColor)
        cg.fillPath()
        cg.addPath(cardPath)
        cg.setStrokeColor(i == 0 ? NSColor(red: 0.55, green: 0.75, blue: 1.0, alpha: 0.85).cgColor : NSColor.white.withAlphaComponent(0.22).cgColor)
        cg.setLineWidth(max(1, size * (i == 0 ? 0.008 : 0.004)))
        cg.strokePath()

        // Inner mock window content lines
        let inner = cardRect.insetBy(dx: cardW * 0.12, dy: cardH * 0.16)
        let headerBar = CGRect(x: inner.minX, y: inner.maxY - inner.height * 0.18, width: inner.width * 0.65, height: inner.height * 0.14)
        cg.addPath(CGPath(roundedRect: headerBar, cornerWidth: headerBar.height / 2, cornerHeight: headerBar.height / 2, transform: nil))
        cg.setFillColor(NSColor.white.withAlphaComponent(0.65).cgColor)
        cg.fillPath()

        let thumb = CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: inner.height * 0.68)
        cg.addPath(CGPath(roundedRect: thumb, cornerWidth: rect.width * 0.025, cornerHeight: rect.width * 0.025, transform: nil))
        cg.setFillColor(
            (i == 0
                ? NSColor(red: 0.42, green: 0.62, blue: 0.98, alpha: 0.45)
                : NSColor(red: 0.36, green: 0.84, blue: 0.62, alpha: 0.32)
            ).cgColor
        )
        cg.fillPath()
    }

    // Subtle glass rim around squircle
    cg.addPath(squircle)
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
    cg.setLineWidth(max(1, size * 0.006))
    cg.strokePath()
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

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
    try renderIcon(pixels: px).write(to: iconset.appendingPathComponent(name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconset.path, "-o", outICNS.path]
try proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0 else {
    fputs("iconutil failed\n", stderr)
    exit(1)
}
try? FileManager.default.removeItem(at: iconset)
print("Generated \(outICNS.path)")
