// Renders Resources/AppIcon.icns. Usage: swift scripts/make-icon.swift <output.icns>
import AppKit

let output = CommandLine.arguments.dropFirst().first ?? "Resources/AppIcon.icns"
let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.09
    let tile = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = tile.width * 0.225

    // Tile with a warm gradient.
    let shape = NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius)
    NSGradient(colors: [
        NSColor(red: 0.90, green: 0.55, blue: 0.42, alpha: 1),
        NSColor(red: 0.74, green: 0.34, blue: 0.22, alpha: 1),
    ])!.draw(in: shape, angle: -90)

    // Two usage bars.
    let barH = tile.height * 0.11
    let barW = tile.width * 0.62
    let x = tile.midX - barW / 2
    for (i, fraction) in [0.68, 0.36].enumerated() {
        let y = tile.midY + (i == 0 ? barH * 0.9 : -barH * 1.9)
        let track = NSRect(x: x, y: y, width: barW, height: barH)
        NSColor.white.withAlphaComponent(0.28).setFill()
        NSBezierPath(roundedRect: track, xRadius: barH / 2, yRadius: barH / 2).fill()
        var fill = track
        fill.size.width = barW * fraction
        NSColor.white.setFill()
        NSBezierPath(roundedRect: fill, xRadius: barH / 2, yRadius: barH / 2).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", output]
try task.run()
task.waitUntilExit()
print("Wrote \(output)")
