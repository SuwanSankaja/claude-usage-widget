import AppKit
import QuartzCore
import SwiftUI

enum MascotMood: Hashable {
    case sleeping   // signed out
    case calm
    case busy       // ≥ 60% used
    case stressed   // ≥ 90%
    case maxed      // limit reached

    @MainActor
    init(store: UsageStore) {
        guard store.isSignedIn else { self = .sleeping; return }
        let session = store.snapshot?.session?.utilization ?? 0
        let weekly = store.snapshot?.weekly?.utilization ?? 0
        switch max(session, weekly) {
        case 100...: self = .maxed
        case 90..<100: self = .stressed
        case 60..<90: self = .busy
        default: self = .calm
        }
    }

    var color: NSColor {
        switch self {
        case .sleeping: NSColor(red: 0.66, green: 0.29, blue: 0.21, alpha: 1)
        case .calm, .busy: NSColor(red: 0.85, green: 0.34, blue: 0.22, alpha: 1)
        case .stressed: NSColor(red: 0.88, green: 0.24, blue: 0.17, alpha: 1)
        case .maxed: NSColor(red: 0.80, green: 0.14, blue: 0.12, alpha: 1)
        }
    }

    /// Animation ticks per walking step. All divide `MascotRenderer.loopTicks / 2`.
    var ticksPerStep: Int {
        switch self {
        case .sleeping: 8
        case .calm: 4
        case .busy: 3
        case .stressed, .maxed: 2
        }
    }
}

/// The pixel critter. Frames are rendered once into a looping Core Animation
/// keyframe animation, so playback runs in the render server, not in this process.
struct PixelMascot: NSViewRepresentable {
    var mood: MascotMood
    var lookingAround = false
    var paused = false

    func makeNSView(context: Context) -> MascotLayerView { MascotLayerView() }

    func updateNSView(_ view: MascotLayerView, context: Context) {
        view.update(mood: mood, lookingAround: lookingAround, paused: paused)
    }
}

final class MascotLayerView: NSView {
    private var configuration: MascotRenderer.Key?
    private var isPaused = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
        layer?.magnificationFilter = .nearest
        setAccessibilityLabel("Claude usage mascot")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var intrinsicContentSize: NSSize { MascotRenderer.pointSize }

    func update(mood: MascotMood, lookingAround: Bool, paused: Bool) {
        guard let layer else { return }
        let key = MascotRenderer.Key(mood: mood, lookingAround: lookingAround)
        if key != configuration {
            configuration = key
            let animation = MascotRenderer.animation(for: key, scale: window?.backingScaleFactor ?? 2)
            layer.removeAllAnimations()
            layer.contents = animation.values?.first
            layer.add(animation, forKey: "loop")
        }
        setPaused(paused)
    }

    private func setPaused(_ paused: Bool) {
        guard let layer, paused != isPaused else { return }
        isPaused = paused
        if paused {
            let now = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = now
        } else {
            let pausedAt = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - pausedAt
        }
    }
}

enum MascotRenderer {
    struct Key: Hashable {
        var mood: MascotMood
        var lookingAround: Bool
    }

    static let fps = 6.0
    static let loopTicks = 96
    static let pointSize = NSSize(width: 64, height: 46)
    private static let gridWidth: CGFloat = 16
    @MainActor private static var cache: [Key: CAKeyframeAnimation] = [:]

    @MainActor
    static func animation(for key: Key, scale: CGFloat) -> CAKeyframeAnimation {
        if let cached = cache[key] { return cached }

        // Many ticks look identical, so render each distinct pose only once.
        var images: [Pose: CGImage] = [:]
        let values: [CGImage] = (0..<loopTicks).map { tick in
            let pose = Pose(key: key, tick: tick)
            if let image = images[pose] { return image }
            let image = render(pose, scale: scale)
            images[pose] = image
            return image
        }

        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = values
        animation.keyTimes = (0...loopTicks).map { NSNumber(value: Double($0) / Double(loopTicks)) }
        animation.calculationMode = .discrete
        animation.duration = Double(loopTicks) / fps
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        cache[key] = animation
        return animation
    }

    /// Everything that changes between frames, in grid units.
    private struct Pose: Hashable {
        var mood: MascotMood
        var phase: Int
        var look: CGFloat
        var eyesClosed: Bool
        var dropStep: Int?
        var zStep: Int?

        init(key: Key, tick: Int) {
            mood = key.mood
            phase = (tick / mood.ticksPerStep) % 2
            look = 0
            if key.lookingAround {
                look = (tick / 3) % 2 == 0 ? -0.5 : 0.5
            } else if mood == .calm || mood == .busy {
                switch tick {
                case 48..<60: look = -0.5
                case 66..<78: look = 0.5
                default: break
                }
            }
            eyesClosed = mood == .sleeping || tick % 48 == 20
            dropStep = mood == .stressed || mood == .maxed ? tick % 8 : nil
            zStep = mood == .sleeping ? tick % 16 : nil
        }
    }

    /// A still, standing pose for icons and headers.
    static func stillImage(mood: MascotMood = .calm, scale: CGFloat = 2) -> NSImage {
        let pose = Pose(key: Key(mood: mood, lookingAround: false), tick: 0)
        return NSImage(cgImage: render(pose, scale: scale, groundShadow: false), size: pointSize)
    }

    private static func render(_ pose: Pose, scale: CGFloat, groundShadow: Bool = true) -> CGImage {
        let width = Int(pointSize.width * scale)
        let height = Int(pointSize.height * scale)
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let u = pointSize.width / gridWidth * scale
        // Draw with y pointing down, like the grid.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        let sleeping = pose.mood == .sleeping
        let bob: CGFloat = pose.phase == 0 ? 0 : 0.5
        let shake: CGFloat = pose.mood == .maxed && pose.phase == 0 ? 0.25 : 0
        let top = 1 - bob
        let ground: CGFloat = 11
        let body = pose.mood.color.cgColor
        let eye = NSColor(white: 0.08, alpha: 1).cgColor

        func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CGColor) {
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: (x + shake) * u, y: y * u, width: w * u, height: h * u))
        }

        // Soft shadow on the ground, smaller while hopping up.
        if groundShadow {
            let shadowWidth: CGFloat = bob > 0 ? 11 : 12
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.22).cgColor)
            ctx.fillEllipse(in: CGRect(x: (8 - shadowWidth / 2) * u, y: (ground - 0.1) * u, width: shadowWidth * u, height: 0.6 * u))
        }

        // Legs: alternate pairs lift while walking.
        for (index, x) in [3, 5, 10, 12].enumerated() {
            let lifted: CGFloat = !sleeping && index % 2 == pose.phase ? 0.5 : 0
            fill(CGFloat(x), top + 8, 1, ground - (top + 8) - lifted, body)
        }

        // Body and arms, waving in opposite directions.
        fill(2, top, 12, 8, body)
        let wave: CGFloat = sleeping ? 0 : (pose.phase == 0 ? 0 : 0.5)
        fill(0, top + 4 - wave, 2, 2, body)
        fill(14, top + 4 - (0.5 - wave), 2, 2, body)

        // Eyes.
        for x: CGFloat in [4, 11] {
            if pose.eyesClosed {
                fill(x + pose.look, top + 3, 1, 0.5, eye)
            } else if pose.mood == .maxed || pose.mood == .stressed {
                fill(x + pose.look, top + 2.5, 1, 1.5, eye)
            } else {
                fill(x + pose.look, top + 2, 1, 2, eye)
            }
        }

        // Sweat drop when the limit is close.
        if let step = pose.dropStep {
            let drop = CGFloat(step) * 0.25
            fill(13.25, top + 0.5 + drop, 0.5, 0.75,
                 NSColor(red: 0.55, green: 0.80, blue: 1.0, alpha: 1 - drop / 2.5).cgColor)
        }

        // Floating pixel "z" while signed out.
        if let step = pose.zStep {
            let rise = CGFloat(step) / 16
            let color = NSColor.gray.withAlphaComponent(1 - rise).cgColor
            let y = 0.4 - rise * 0.8
            fill(13.5, y, 1.5, 0.5, color)
            fill(14.25, y + 0.5, 0.5, 0.5, color)
            fill(13.5, y + 1, 1.5, 0.5, color)
        }

        return ctx.makeImage()!
    }
}
