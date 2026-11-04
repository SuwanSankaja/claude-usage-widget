// Renders Resources/AppIcon.icns. Usage: swift scripts/make-icon.swift <output.icns>
// The critter matches the grid in Sources/ClaudeUsageWidget/Views/PixelMascot.swift.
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
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .none
    let s = CGFloat(px)
    let inset = s * 0.09
    let tile = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = tile.width * 0.225

    // Dark tile with a soft top highlight.
    let shape = NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius)
    NSGradient(colors: [
        NSColor(white: 0.20, alpha: 1),
        NSColor(white: 0.08, alpha: 1),
    ])!.draw(in: shape, angle: -90)
    NSColor.white.withAlphaComponent(0.08).setStroke()
    shape.lineWidth = max(1, s * 0.004)
    shape.stroke()

    // Critter on a 16 × 10 grid, centered, with y pointing down.
    let u = (tile.width * 0.68 / 16).rounded(.down).clamped(min: 1)
    let originX = tile.midX - 8 * u
    let originY = tile.midY + 5 * u
    func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: NSColor) {
        color.setFill()
        NSRect(x: originX + x * u, y: originY - (y + h) * u, width: w * u, height: h * u).fill()
    }
    let body = NSColor(red: 0.85, green: 0.34, blue: 0.22, alpha: 1)
    let eye = NSColor(white: 0.08, alpha: 1)
    fill(2, 0, 12, 8, body)
    fill(0, 4, 2, 2, body)
    fill(14, 4, 2, 2, body)
    for x: CGFloat in [3, 5, 10, 12] { fill(x, 8, 1, 2, body) }
    for x: CGFloat in [4, 11] { fill(x, 2, 1, 2, eye) }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

extension CGFloat {
    func clamped(min lower: CGFloat) -> CGFloat { Swift.max(lower, self) }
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
