#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

let specs: [(name: String, px: Int)] = [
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

func renderIcon(size px: Int) -> Data {
    let s = CGFloat(px)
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
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // macOS standard icon inset (~9% margin for squircle)
    let inset = s * 0.085
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

    ctx.saveGState()
    bgPath.addClip()

    // Rich deep indigo -> vibrant cobalt gradient
    let colors = [
        NSColor(calibratedRed: 0.09, green: 0.14, blue: 0.34, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.17, green: 0.36, blue: 0.88, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.44, green: 0.22, blue: 0.86, alpha: 1).cgColor
    ] as CFArray
    let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: rect.minX, y: rect.minY),
        end: CGPoint(x: rect.maxX, y: rect.maxY),
        options: []
    )

    // Subtle glowing radial highlight at top-left
    let glowColors = [
        NSColor(calibratedRed: 0.42, green: 0.82, blue: 1.0, alpha: 0.38).cgColor,
        NSColor(calibratedRed: 0.42, green: 0.82, blue: 1.0, alpha: 0.0).cgColor
    ] as CFArray
    let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0, 1])!
    ctx.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: rect.minX + rect.width * 0.3, y: rect.maxY - rect.height * 0.22),
        startRadius: 0,
        endCenter: CGPoint(x: rect.minX + rect.width * 0.3, y: rect.maxY - rect.height * 0.22),
        endRadius: rect.width * 0.65,
        options: []
    )
    ctx.restoreGState()

    // Subtle crisp inner border
    NSColor.white.withAlphaComponent(0.22).setStroke()
    bgPath.lineWidth = max(1, s * 0.012)
    bgPath.stroke()

    // Draw clean 5-bar waveform centered
    let barHeights: [CGFloat] = [0.22, 0.42, 0.60, 0.44, 0.24]
    let barWidth = rect.width * 0.088
    let barSpacing = rect.width * 0.056
    let totalW = CGFloat(barHeights.count) * barWidth + CGFloat(barHeights.count - 1) * barSpacing
    let startX = rect.midX - totalW / 2
    let centerY = rect.midY + rect.height * 0.02

    for (i, frac) in barHeights.enumerated() {
        let h = rect.height * frac
        let x = startX + CGFloat(i) * (barWidth + barSpacing)
        let y = centerY - h / 2
        let barRect = CGRect(x: x, y: y, width: barWidth, height: h)
        let pill = NSBezierPath(roundedRect: barRect, xRadius: barWidth / 2, yRadius: barWidth / 2)

        if i == 2 {
            NSColor.white.setFill()
        } else if i == 1 || i == 3 {
            NSColor(calibratedRed: 0.84, green: 0.94, blue: 1.0, alpha: 0.94).setFill()
        } else {
            NSColor(calibratedRed: 0.66, green: 0.86, blue: 1.0, alpha: 0.82).setFill()
        }
        pill.fill()
    }

    // Small crisp "粵" badge at bottom-right for sizes >= 64px
    if px >= 64 {
        let badgeSize = rect.width * 0.31
        let badgeRect = CGRect(
            x: rect.maxX - badgeSize - rect.width * 0.07,
            y: rect.minY + rect.height * 0.07,
            width: badgeSize,
            height: badgeSize
        )
        let badgePath = NSBezierPath(ovalIn: badgeRect)
        NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.22, alpha: 0.88).setFill()
        badgePath.fill()
        NSColor.white.withAlphaComponent(0.32).setStroke()
        badgePath.lineWidth = max(1, s * 0.01)
        badgePath.stroke()

        let fontSize = badgeSize * 0.56
        let font = NSFont(name: "PingFangHK-Semibold", size: fontSize)
            ?? NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: "粵", attributes: attrs)
        let strSize = str.size()
        let strOrigin = CGPoint(
            x: badgeRect.midX - strSize.width / 2,
            y: badgeRect.midY - strSize.height / 2 + badgeSize * 0.03
        )
        str.draw(at: strOrigin)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for spec in specs {
    let data = renderIcon(size: spec.px)
    try data.write(to: outputDir.appendingPathComponent(spec.name))
}
print("Generated iconset at \(outputDir.path)")
