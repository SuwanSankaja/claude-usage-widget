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
    init(account: AccountSession?) {
        guard let account, account.isSignedIn else { self = .sleeping; return }
        let session = account.snapshot?.session?.utilization ?? 0
        let weekly = account.snapshot?.weekly?.utilization ?? 0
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

    /// Multiplier for every animation period: higher is slower and calmer.
    var tempo: Double {
        switch self {
        case .sleeping: 1.6
        case .calm: 1.0
        case .busy: 0.75
        case .stressed: 0.55
        case .maxed: 0.5
        }
    }
}

/// A hand held with a neighbouring critter.
struct MascotGrip: Equatable {
    /// From this critter's hand to the clasp, in stage points (64 × 46 stage, y down).
    var reach: CGVector
    /// Curve control point for the arm, relative to the hand.
    var control: CGVector
    /// Where in the shared swing cycle this pair of hands is (0–1), so a wave runs around the ring.
    var phase: Double
}

/// The pixel critter, built from separate layers (body, arms, legs, eyes) that
/// each get smooth, eased Core Animation loops. Playback runs in the render
/// server at the display's frame rate, so it costs this process nothing.
struct PixelMascot: NSViewRepresentable {
    var mood: MascotMood
    var lookingAround = false
    var paused = false
    /// Hands held with neighbouring critters.
    var leftGrip: MascotGrip?
    var rightGrip: MascotGrip?
    /// Where the eyes rest, toward the critter's companions (stage points).
    var gaze: CGVector = .zero
    /// Gold outline: this is the account Claude Code is signed in with.
    var highlighted = false

    func makeNSView(context: Context) -> MascotLayerView { MascotLayerView() }

    func updateNSView(_ view: MascotLayerView, context: Context) {
        view.update(mood: mood, lookingAround: lookingAround, leftGrip: leftGrip, rightGrip: rightGrip, gaze: gaze, highlighted: highlighted, paused: paused)
    }
}

final class MascotLayerView: NSView {
    private struct Configuration: Equatable {
        var mood: MascotMood
        var lookingAround: Bool
        var leftGrip: MascotGrip?
        var rightGrip: MascotGrip?
        var gaze: CGVector
        var highlighted: Bool
    }

    /// One grid unit in points; the critter is 16 × 11.5 units.
    static let u: CGFloat = 4
    private static let eyeColor = NSColor(white: 0.08, alpha: 1).cgColor
    static let gold = NSColor(red: 1.0, green: 0.78, blue: 0.22, alpha: 1)
    /// Thickness of the gold outline, in stage points.
    private static let outlineWidth: CGFloat = 1.4

    private let stage = CALayer()
    private var configuration: Configuration?
    private var isPaused = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        stage.isGeometryFlipped = true // y grows downward, like the grid
        layer?.addSublayer(stage)
        setAccessibilityLabel("Claude usage mascot")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var intrinsicContentSize: NSSize { MascotRenderer.pointSize }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The critter is laid out on a fixed 64 × 46 pt stage and scaled to fit,
        // so it stays crisp at any mascot size.
        let scale = bounds.width / MascotRenderer.pointSize.width
        stage.bounds = CGRect(origin: .zero, size: MascotRenderer.pointSize)
        stage.position = CGPoint(x: bounds.midX, y: bounds.midY)
        stage.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        CATransaction.commit()
    }

    func update(mood: MascotMood, lookingAround: Bool, leftGrip: MascotGrip?, rightGrip: MascotGrip?, gaze: CGVector, highlighted: Bool, paused: Bool) {
        let next = Configuration(mood: mood, lookingAround: lookingAround, leftGrip: leftGrip, rightGrip: rightGrip, gaze: gaze, highlighted: highlighted)
        if next != configuration {
            configuration = next
            build(next)
        }
        setPaused(paused)
    }

    // MARK: - Building

    private func build(_ config: Configuration) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        stage.sublayers?.forEach { $0.removeFromSuperlayer() }
        stage.bounds = CGRect(origin: .zero, size: MascotRenderer.pointSize)

        let u = Self.u
        let mood = config.mood
        let t = mood.tempo
        let sleeping = mood == .sleeping
        let bodyColor = mood.color.cgColor

        // Ground shadow: stays put, shrinks and fades as the critter floats up.
        let shadow = CAShapeLayer()
        shadow.frame = CGRect(x: 2.5 * u, y: 10.8 * u, width: 11 * u, height: 0.6 * u)
        shadow.path = CGPath(ellipseIn: shadow.bounds, transform: nil)
        shadow.fillColor = NSColor.black.withAlphaComponent(0.28).cgColor
        stage.addSublayer(shadow)

        // floater (vertical float) › critter (shiver) › parts
        let floater = container(in: stage)

        // The figure is drawn once, or twice for the Claude Code account: first as a
        // slightly larger gold silhouette, then the critter itself on top. Both get the
        // same animations, so the outline hugs the critter as it moves.
        let passes: [(color: CGColor, grow: CGFloat)] = config.highlighted
            ? [(Self.gold.cgColor, Self.outlineWidth), (bodyColor, 0)]
            : [(bodyColor, 0)]
        var critters: [CALayer] = []
        var legs: [(index: Int, layer: CALayer)] = []
        var leftArms: [CALayer] = []
        var rightArms: [CALayer] = []
        for pass in passes {
            // Held hands hang off the floater, so mood effects on the body never pull them apart.
            if let grip = config.leftGrip { holdingArm(x: 0, grip: grip, color: pass.color, grow: pass.grow, in: floater) }
            if let grip = config.rightGrip { holdingArm(x: 14, grip: grip, color: pass.color, grow: pass.grow, in: floater) }
            let figure = container(in: floater)
            for (index, x) in [3, 5, 10, 12].enumerated() {
                legs.append((index, block(CGFloat(x), 8.5, 1, 2.3, pass.color, grow: pass.grow, in: figure)))
            }
            if config.leftGrip == nil { leftArms.append(block(0, 5, 2, 2, pass.color, grow: pass.grow, in: figure)) }
            if config.rightGrip == nil { rightArms.append(block(14, 5, 2, 2, pass.color, grow: pass.grow, in: figure)) }
            block(2, 1, 12, 8, pass.color, grow: pass.grow, in: figure)
            critters.append(figure)
        }
        let critter = critters.last!

        // eyeLook (glancing) › eyeBlink (blinking) › two eyes
        let eyeLook = container(in: critter)
        // Rest the eyes toward the critter's companions.
        eyeLook.frame = eyeLook.frame.offsetBy(dx: config.gaze.dx, dy: config.gaze.dy)
        let eyeBlink = CALayer()
        let eyeHeight: CGFloat = sleeping ? 0.5 : (mood == .stressed || mood == .maxed ? 1.5 : 2)
        let eyeTop: CGFloat = sleeping ? 4.25 : 5 - eyeHeight
        eyeBlink.frame = CGRect(x: 4 * u, y: eyeTop * u, width: 8 * u, height: eyeHeight * u)
        eyeLook.addSublayer(eyeBlink)
        block(0, 0, 1, eyeHeight, Self.eyeColor, in: eyeBlink)
        block(7, 0, 1, eyeHeight, Self.eyeColor, in: eyeBlink)

        // Gentle float, with the shadow reacting to the height. Critters holding hands
        // all float together, on the same beat, so their hands stay joined.
        let holding = config.leftGrip != nil || config.rightGrip != nil
        let floatPeriod = holding ? 2.6 : 2.6 * t
        let floatHeight: CGFloat = holding ? -2 : (sleeping ? -1 : -2.5)
        oscillate(floater, "transform.translation.y", from: 0, to: floatHeight, period: floatPeriod, aligned: holding)
        oscillate(shadow, "transform.scale.x", from: 1, to: sleeping ? 0.92 : 0.78, period: floatPeriod, aligned: holding)
        oscillate(shadow, "opacity", from: 1, to: sleeping ? 0.85 : 0.55, period: floatPeriod, aligned: holding)

        if !sleeping {
            // Arms sway out of step; legs paddle in alternating pairs.
            let limbPeriod = 1.3 * t
            for arm in leftArms {
                oscillate(arm, "transform.translation.y", from: 0.5, to: -1.5, period: limbPeriod)
            }
            for arm in rightArms {
                oscillate(arm, "transform.translation.y", from: 0.5, to: -1.5, period: limbPeriod, phase: 0.5)
            }
            for leg in legs {
                oscillate(leg.layer, "transform.translation.y", from: 0, to: -1.4, period: limbPeriod, phase: leg.index % 2 == 0 ? 0 : 0.5)
            }

            // Quick, natural blink every few seconds.
            loop(eyeBlink, "transform.scale.y", values: [1, 1, 0.1, 1], keyTimes: [0, 0.94, 0.965, 1], duration: 4.4)

            if config.lookingAround {
                oscillate(eyeLook, "transform.translation.x", from: -1.5, to: 1.5, period: 0.9)
            } else if config.gaze != .zero {
                // Mostly watching its companions, now and then a glance out at you.
                let back = -config.gaze.dx
                loop(eyeLook, "transform.translation.x",
                     values: [0, 0, back, back, 0, 0],
                     keyTimes: [0, 0.55, 0.6, 0.76, 0.81, 1],
                     duration: 11)
            } else {
                // Now and then, glance left, then right.
                loop(eyeLook, "transform.translation.x",
                     values: [0, 0, -1.5, -1.5, 0, 0, 1.5, 1.5, 0, 0],
                     keyTimes: [0, 0.30, 0.34, 0.46, 0.50, 0.62, 0.66, 0.78, 0.82, 1],
                     duration: 9.5)
            }
        } else {
            // Slow breathing while asleep, plus a drifting "z".
            for figure in critters {
                oscillate(figure, "transform.scale.y", from: 1, to: 0.97, period: floatPeriod, anchorBottom: true)
            }
            let z = container(in: stage)
            z.frame = CGRect(x: 13.4 * u, y: 0.3 * u, width: 2 * u, height: 2 * u)
            // 4 × 4 pixel "Z" with a real diagonal.
            let gray = NSColor.secondaryLabelColor.cgColor
            let c: CGFloat = 0.4
            block(0, 0, 4 * c, c, gray, in: z)
            block(2 * c, c, c, c, gray, in: z)
            block(c, 2 * c, c, c, gray, in: z)
            block(0, 3 * c, 4 * c, c, gray, in: z)
            loop(z, "transform.translation.y", values: [3, -3], keyTimes: [0, 1], duration: 3.2, easing: .easeOut)
            loop(z, "transform.translation.x", values: [0, 2], keyTimes: [0, 1], duration: 3.2, easing: .easeOut)
            loop(z, "opacity", values: [0, 1, 1, 0], keyTimes: [0, 0.2, 0.6, 1], duration: 3.2)
        }

        if mood == .stressed || mood == .maxed {
            // A sweat drop that slides down and fades.
            let drop = block(13.25, 1.5, 0.6, 0.9, NSColor(red: 0.55, green: 0.80, blue: 1, alpha: 1).cgColor, in: critter)
            drop.cornerRadius = 0.3 * u
            loop(drop, "transform.translation.y", values: [0, 7, 7], keyTimes: [0, 0.6, 1], duration: 1.8, easing: .easeIn)
            loop(drop, "opacity", values: [0, 1, 0, 0], keyTimes: [0, 0.1, 0.6, 1], duration: 1.8)
        }

        if mood == .maxed {
            // A short nervous shiver every few seconds.
            for figure in critters {
                loop(figure, "transform.translation.x",
                     values: [0, 0.8, -0.8, 0.8, -0.8, 0, 0],
                     keyTimes: [0, 0.03, 0.06, 0.09, 0.12, 0.15, 1],
                     duration: 3, easing: .linear)
            }
        }
    }

    /// An arm reaching out in a soft curve to a clasp with a neighbour. Both neighbours
    /// draw their half of the same curve and swing it on the same clock and phase,
    /// so the hands stay joined while they swing.
    private func holdingArm(x: CGFloat, grip: MascotGrip, color: CGColor, grow: CGFloat = 0, in parent: CALayer) {
        let u = Self.u
        let rig = container(in: parent)
        let shoulder = block(x, 5, 2, 2, color, grow: grow, in: rig)
        shoulder.cornerRadius = 0.4 * u + grow

        let hand = CGPoint(x: (x + 1) * u, y: 6 * u)
        let end = CGPoint(x: hand.x + grip.reach.dx, y: hand.y + grip.reach.dy)
        let arm = CAShapeLayer()
        arm.frame = rig.bounds
        let path = CGMutablePath()
        path.move(to: hand)
        path.addQuadCurve(to: end, control: CGPoint(x: hand.x + grip.control.dx, y: hand.y + grip.control.dy))
        arm.path = path
        arm.strokeColor = color
        arm.fillColor = nil
        arm.lineWidth = 1.5 * u + grow * 2
        arm.lineCap = .round
        rig.addSublayer(arm)

        // Two rounded hands closing around each other.
        let clasp = CALayer()
        clasp.backgroundColor = color
        clasp.bounds = CGRect(x: 0, y: 0, width: 2.5 * u + grow * 2, height: 2.2 * u + grow * 2)
        clasp.cornerRadius = 1.0 * u + grow
        clasp.position = end
        rig.addSublayer(clasp)

        // A slow, gentle swing.
        oscillate(rig, "transform.translation.y", from: 0.4, to: -1.2, period: 2.6, phase: grip.phase, aligned: true)
    }

    @discardableResult
    private func block(
        _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CGColor,
        grow: CGFloat = 0, in parent: CALayer
    ) -> CALayer {
        let u = Self.u
        let layer = CALayer()
        layer.frame = CGRect(x: x * u, y: y * u, width: w * u, height: h * u).insetBy(dx: -grow, dy: -grow)
        layer.backgroundColor = color
        parent.addSublayer(layer)
        return layer
    }

    private func container(in parent: CALayer) -> CALayer {
        let layer = CALayer()
        layer.frame = parent.bounds
        parent.addSublayer(layer)
        return layer
    }

    // MARK: - Animations

    /// Eases back and forth between two values forever, like a sine wave.
    private func oscillate(
        _ layer: CALayer, _ keyPath: String, from: CGFloat, to: CGFloat,
        period: CFTimeInterval, phase: Double = 0, anchorBottom: Bool = false, aligned: Bool = false
    ) {
        if anchorBottom {
            let frame = layer.frame
            layer.anchorPoint = CGPoint(x: 0.5, y: 1)
            layer.frame = frame
        }
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = period / 2
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.timeOffset = period * phase
        if aligned {
            // Start at the point in the cycle given by the clock rather than "now", so
            // critters built at different moments still move in step.
            let now = layer.convertTime(CACurrentMediaTime(), from: nil)
            animation.timeOffset += now.truncatingRemainder(dividingBy: period)
        }
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: keyPath)
    }

    private func loop(
        _ layer: CALayer, _ keyPath: String, values: [CGFloat], keyTimes: [Double],
        duration: CFTimeInterval, easing: CAMediaTimingFunctionName = .easeInEaseOut
    ) {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.keyTimes = keyTimes.map { NSNumber(value: $0) }
        animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: easing), count: max(1, values.count - 1))
        animation.duration = duration
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: keyPath)
    }

    private func setPaused(_ paused: Bool) {
        guard let layer, paused != isPaused else { return }
        isPaused = paused
        if paused {
            let now = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = now
        } else {
            // Rejoin the live clock rather than carrying on from the paused frame,
            // so neighbouring critters stay in step. The jump happens while unseen.
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
        }
    }
}

/// Still renders of the critter for icons and headers.
enum MascotRenderer {
    static let pointSize = NSSize(width: 64, height: 46)

    static func stillImage(mood: MascotMood = .calm, scale: CGFloat = 2) -> NSImage {
        let width = Int(pointSize.width * scale)
        let height = Int(pointSize.height * scale)
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let u = pointSize.width / 16 * scale
        // Draw with y pointing down, like the grid.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CGColor) {
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: x * u, y: y * u, width: w * u, height: h * u))
        }
        let body = mood.color.cgColor
        let eye = NSColor(white: 0.08, alpha: 1).cgColor
        for x: CGFloat in [3, 5, 10, 12] { fill(x, 9, 1, 2, body) }
        fill(2, 1, 12, 8, body)
        fill(0, 5, 2, 2, body)
        fill(14, 5, 2, 2, body)
        for x: CGFloat in [4, 11] { fill(x, 3, 1, 2, eye) }

        return NSImage(cgImage: ctx.makeImage()!, size: pointSize)
    }
}
