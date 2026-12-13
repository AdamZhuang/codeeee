#!/usr/bin/env swift
import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Generates the Codeeee macOS app icon: Big Sur squircle, graphite fill,
// stroked letter C + orange caret. Geometry is specified in a 1024×1024
// mockup that treated the squircle as the full canvas; coordinates are
// mapped into the 824×824 centered icon body.

let canvasSize = 1024
let iconSize: CGFloat = 824
let margin: CGFloat = 100
let cornerRadius = iconSize * 0.2237
let mockupScale = iconSize / 1024.0

func mapPoint(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    CGPoint(x: margin + x * mockupScale, y: margin + y * mockupScale)
}

func mapLen(_ value: CGFloat) -> CGFloat {
    value * mockupScale
}

func srgb(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func repoRootURL() -> URL {
    let scriptPath = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    return scriptPath.deletingLastPathComponent().deletingLastPathComponent()
}

func renderIcon() -> CGImage {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: canvasSize,
        height: canvasSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fputs("Failed to allocate 1024×1024 bitmap\n", stderr)
        exit(1)
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    ctx.clear(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))

    // Flip to top-left origin so mockup (SVG-style) coordinates map directly.
    ctx.translateBy(x: 0, y: CGFloat(canvasSize))
    ctx.scaleBy(x: 1, y: -1)

    let body = CGRect(x: margin, y: margin, width: iconSize, height: iconSize)
    let squircle = CGPath(
        roundedRect: body,
        cornerWidth: cornerRadius,
        cornerHeight: cornerRadius,
        transform: nil
    )

    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let gradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [srgb(0x3E4146), srgb(0x232326)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: body.midX, y: body.minY),
        end: CGPoint(x: body.midX, y: body.maxY),
        options: []
    )

    let shine = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            srgb(0xFFFFFF, alpha: 0.18),
            srgb(0xFFFFFF, alpha: 0)
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        shine,
        start: CGPoint(x: body.midX, y: body.minY),
        end: CGPoint(x: body.midX, y: body.minY + iconSize * 0.40),
        options: []
    )

    // C: M 640 340 A 220 220 0 1 0 640 684  (large-arc, SVG sweep 0)
    let start = mapPoint(640, 340)
    let end = mapPoint(640, 684)
    let radius = mapLen(220)
    let halfChord = (end.y - start.y) / 2.0
    let centerOffset = sqrt(max(0, radius * radius - halfChord * halfChord))
    let center = CGPoint(x: start.x - centerOffset, y: (start.y + end.y) / 2.0)
    let startAngle = atan2(start.y - center.y, start.x - center.x)
    let endAngle = atan2(end.y - center.y, end.x - center.x)

    ctx.setStrokeColor(srgb(0xF4F1EA))
    ctx.setLineWidth(mapLen(100))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.beginPath()
    // After the y-flip, clockwise in user space traces the large left-hand C.
    ctx.addArc(
        center: center,
        radius: radius,
        startAngle: startAngle,
        endAngle: endAngle,
        clockwise: true
    )
    ctx.strokePath()

    // Caret: rounded rect x=678 y=430 w=52 h=164 rx=26
    let caretOrigin = mapPoint(678, 430)
    let caretRect = CGRect(
        x: caretOrigin.x,
        y: caretOrigin.y,
        width: mapLen(52),
        height: mapLen(164)
    )
    let caretRadius = mapLen(26)
    ctx.setFillColor(srgb(0xE8A317))
    ctx.addPath(
        CGPath(
            roundedRect: caretRect,
            cornerWidth: caretRadius,
            cornerHeight: caretRadius,
            transform: nil
        )
    )
    ctx.fillPath()

    ctx.restoreGState()

    guard let image = ctx.makeImage() else {
        fputs("Failed to create CGImage\n", stderr)
        exit(1)
    }
    return image
}

func writePNG(_ image: CGImage, to url: URL) {
    try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        fputs("Failed to create PNG destination: \(url.path)\n", stderr)
        exit(1)
    }
    CGImageDestinationAddImage(dest, image, [
        kCGImagePropertyDPIWidth: 72,
        kCGImagePropertyDPIHeight: 72
    ] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
        fputs("Failed to write PNG: \(url.path)\n", stderr)
        exit(1)
    }
}

func scaledImage(_ image: CGImage, size: Int) -> CGImage {
    if image.width == size && image.height == size { return image }
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fputs("Failed to allocate \(size)×\(size) bitmap\n", stderr)
        exit(1)
    }
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let scaled = ctx.makeImage() else {
        fputs("Failed to scale icon to \(size)×\(size)\n", stderr)
        exit(1)
    }
    return scaled
}

func writeICNS(from image: CGImage, to url: URL) {
    let fm = FileManager.default
    let iconset = fm.temporaryDirectory.appendingPathComponent("CodeeeeAppIcon.iconset")
    try? fm.removeItem(at: iconset)
    do {
        try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
    } catch {
        fputs("Failed to create iconset dir: \(error)\n", stderr)
        exit(1)
    }

    // Standard macOS iconset slots (1x and @2x).
    let slots: [(name: String, size: Int)] = [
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
    for slot in slots {
        writePNG(scaledImage(image, size: slot.size), to: iconset.appendingPathComponent(slot.name))
    }

    try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? fm.removeItem(at: url)

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconset.path, "-o", url.path]
    let errPipe = Pipe()
    process.standardError = errPipe
    process.standardOutput = Pipe()
    do {
        try process.run()
        process.waitUntilExit()
    } catch {
        fputs("Failed to run iconutil: \(error)\n", stderr)
        exit(1)
    }
    if process.terminationStatus != 0 {
        let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        fputs("iconutil failed (\(process.terminationStatus)): \(err)\n", stderr)
        exit(1)
    }
    try? fm.removeItem(at: iconset)
}

let root = repoRootURL()
let pngURL: URL
let icnsURL: URL
if CommandLine.arguments.count >= 3 {
    pngURL = URL(fileURLWithPath: CommandLine.arguments[1])
    icnsURL = URL(fileURLWithPath: CommandLine.arguments[2])
} else if CommandLine.arguments.count == 2 {
    fputs("Usage: generate-app-icon.swift [<output-1024-png> <output-icns>]\n", stderr)
    exit(1)
} else {
    pngURL = root.appendingPathComponent("Assets/AppIcon-1024.png")
    icnsURL = root.appendingPathComponent("Assets/AppIcon.icns")
}

let image = renderIcon()
writePNG(image, to: pngURL)
writeICNS(from: image, to: icnsURL)
print("Generated \(pngURL.path)")
print("Generated \(icnsURL.path)")
