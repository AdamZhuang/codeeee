#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: generate-app-icon.swift <input-jpg> <output-1024-png>\n", stderr)
    exit(1)
}

let inputPath = CommandLine.arguments[1]
let outputPath = CommandLine.arguments[2]

guard let nsImage = NSImage(contentsOfFile: inputPath),
      let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
else {
    fputs("Failed to load input image: \(inputPath)\n", stderr)
    exit(1)
}

let width = cgImage.width
let height = cgImage.height

guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: width,
    pixelsHigh: height,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: width * 4,
    bitsPerPixel: 32
) else {
    fputs("Failed to allocate bitmap\n", stderr)
    exit(1)
}

let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

guard let data = bitmap.bitmapData else {
    fputs("No bitmap data\n", stderr)
    exit(1)
}

func brightness(x: Int, y: Int) -> Double {
    let offset = (y * width + x) * 4
    let r = Double(data[offset]) / 255.0
    let g = Double(data[offset + 1]) / 255.0
    let b = Double(data[offset + 2]) / 255.0
    return 0.299 * r + 0.587 * g + 0.114 * b
}

// Detect dark icon border along center crosshairs (skipping outer white + soft shadow > 0.45)
let midX = width / 2
let midY = height / 2
let darkThreshold = 0.45

var top = 0
while top < midY && brightness(x: midX, y: top) > darkThreshold { top += 1 }
var bottom = height - 1
while bottom > midY && brightness(x: midX, y: bottom) > darkThreshold { bottom -= 1 }
var left = 0
while left < midX && brightness(x: left, y: midY) > darkThreshold { left += 1 }
var right = width - 1
while right > midX && brightness(x: right, y: midY) > darkThreshold { right -= 1 }

// Trim 2px inward so any anti-aliased gray shadow fringe is completely removed
let inset = 2
let cropX = max(0, left + inset)
let cropY = max(0, top + inset)
let cropW = max(100, (right - inset) - cropX + 1)
let cropH = max(100, (bottom - inset) - cropY + 1)

print("Detected icon body bounds: left=\(left) top=\(top) right=\(right) bottom=\(bottom) -> crop=(\(cropX),\(cropY),\(cropW),\(cropH))")

guard let cropped = cgImage.cropping(to: CGRect(x: cropX, y: cropY, width: cropW, height: cropH)) else {
    fputs("Failed to crop image\n", stderr)
    exit(1)
}

// Render onto 1024x1024 transparent canvas with Apple macOS icon proportions (~824x824 centered)
let canvasSize = 1024
let iconSize: CGFloat = 824
let margin: CGFloat = (CGFloat(canvasSize) - iconSize) / 2.0
let cornerRadius: CGFloat = iconSize * 0.2237 // Apple macOS continuous squircle proportion

guard let outBitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvasSize,
    pixelsHigh: canvasSize,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: canvasSize * 4,
    bitsPerPixel: 32
) else {
    fputs("Failed to allocate output bitmap\n", stderr)
    exit(1)
}

let outCtx = NSGraphicsContext(bitmapImageRep: outBitmap)!.cgContext
outCtx.clear(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))

let targetRect = CGRect(x: margin, y: margin, width: iconSize, height: iconSize)
let clipPath = CGPath(roundedRect: targetRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
outCtx.saveGState()
outCtx.addPath(clipPath)
outCtx.clip()
outCtx.interpolationQuality = .high
outCtx.draw(cropped, in: targetRect)
outCtx.restoreGState()

guard let pngData = outBitmap.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

let outURL = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try pngData.write(to: outURL)
print("Generated transparent 1024x1024 icon PNG at: \(outputPath)")
