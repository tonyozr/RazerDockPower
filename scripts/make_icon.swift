#!/usr/bin/env swift
// Generates App/Assets.xcassets/AppIcon.appiconset: a USB-C port with a power bolt.
// Drawn in code (no SF Symbols or third-party logos). Usage: swift scripts/make_icon.swift
import AppKit

// Renders the icon at `size` pixels on the macOS 1024 grid.
func render(size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = size / 1024

    // macOS icon grid: 824pt rounded square centered, with a soft drop shadow.
    let tile = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185 * s, cornerHeight: 185 * s, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 28 * s,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(tilePath); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()

    // Background: graphite gradient.
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                        colors: [NSColor(calibratedRed: 0.20, green: 0.22, blue: 0.26, alpha: 1).cgColor,
                                 NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.10, alpha: 1).cgColor] as CFArray,
                        locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    ctx.restoreGState()

    // USB-C style port: pill outline with an inner tongue.
    let port = CGRect(x: 262 * s, y: 250 * s, width: 500 * s, height: 190 * s)
    let portPath = CGPath(roundedRect: port, cornerWidth: 95 * s, cornerHeight: 95 * s, transform: nil)
    ctx.addPath(portPath)
    ctx.setFillColor(NSColor(calibratedWhite: 0.03, alpha: 1).cgColor); ctx.fillPath()
    ctx.addPath(portPath)
    ctx.setStrokeColor(NSColor(calibratedWhite: 0.85, alpha: 1).cgColor)
    ctx.setLineWidth(26 * s); ctx.strokePath()
    let tongue = CGRect(x: 352 * s, y: 322 * s, width: 320 * s, height: 46 * s)
    ctx.addPath(CGPath(roundedRect: tongue, cornerWidth: 23 * s, cornerHeight: 23 * s, transform: nil))
    ctx.setFillColor(NSColor(calibratedWhite: 0.85, alpha: 1).cgColor); ctx.fillPath()

    // Power bolt above the port.
    let bolt = CGMutablePath()
    let pts: [(CGFloat, CGFloat)] = [(560, 860), (380, 600), (500, 600), (450, 470), (650, 690), (530, 690), (600, 860)]
    bolt.move(to: CGPoint(x: pts[0].0 * s, y: pts[0].1 * s))
    for p in pts.dropFirst() { bolt.addLine(to: CGPoint(x: p.0 * s, y: p.1 * s)) }
    bolt.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 40 * s,
                  color: NSColor(calibratedRed: 1, green: 0.75, blue: 0.1, alpha: 0.6).cgColor)
    ctx.addPath(bolt); ctx.clip()
    let boltGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.25, alpha: 1).cgColor,
                                           NSColor(calibratedRed: 1.0, green: 0.55, blue: 0.10, alpha: 1).cgColor] as CFArray,
                                  locations: [0, 1])!
    ctx.drawLinearGradient(boltGradient, start: CGPoint(x: 0, y: 860 * s), end: CGPoint(x: 0, y: 470 * s), options: [])
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let scriptDir = URL(fileURLWithPath: CommandLine.arguments[0],
                    relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath)).standardizedFileURL
    .deletingLastPathComponent()
let out = scriptDir.deletingLastPathComponent().appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

// (point size, scale) pairs required for a macOS app icon.
let slots: [(Int, Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
var images: [[String: String]] = []
for px in Set(slots.map { $0.0 * $0.1 }) {
    let data = render(size: CGFloat(px)).representation(using: .png, properties: [:])!
    try data.write(to: out.appendingPathComponent("icon_\(px).png"))
}
for (pt, scale) in slots {
    images.append(["idiom": "mac", "size": "\(pt)x\(pt)", "scale": "\(scale)x", "filename": "icon_\(pt * scale).png"])
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: out.appendingPathComponent("Contents.json"))
try #"{"info":{"author":"xcode","version":1}}"#.write(to: out.deletingLastPathComponent().appendingPathComponent("Contents.json"),
                                                     atomically: true, encoding: .utf8)
print("Wrote \(out.path)")
