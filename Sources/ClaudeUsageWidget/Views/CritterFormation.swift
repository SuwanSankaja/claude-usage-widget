import CoreGraphics

/// Where each critter stands when several accounts are shown, and how they hold hands:
/// two side by side, three in a small triangle, four in a square. Each critter holds
/// hands with its neighbours and looks toward them.
enum CritterFormation {
    static let maxCritters = 4

    struct Spot {
        /// Center of the critter (not its pill), in unscaled points.
        var center: CGPoint
        /// Pill and plan go above the critter (top row of a triangle or square),
        /// keeping the group compact and the arms short.
        var labelsAbove = false
        var leftGrip: MascotGrip?
        var rightGrip: MascotGrip?
        /// Where the eyes look, in stage points.
        var gaze: CGVector = .zero
    }

    /// Hands sit 28 pt either side of the critter's center, 1 pt below it.
    private static let handOffset = CGVector(dx: 28, dy: 1)

    static func spots(count: Int) -> [Spot] {
        let n = min(max(count, 1), maxCritters)
        // Clockwise from the top-left; vertical gaps fit one critter's legs and shadow.
        let centers: [CGPoint] = switch n {
        case 1: [.zero]
        case 2: [CGPoint(x: -36, y: 0), CGPoint(x: 36, y: 0)]
        case 3: [CGPoint(x: 0, y: 0), CGPoint(x: 44, y: 62), CGPoint(x: -44, y: 62)]
        default: [CGPoint(x: -40, y: 0), CGPoint(x: 40, y: 0), CGPoint(x: 40, y: 62), CGPoint(x: -40, y: 62)]
        }
        var spots = centers.map { Spot(center: $0, labelsAbove: n > 2 && $0.y == 0) }
        guard n > 1 else { return spots }

        let middle = CGPoint(
            x: centers.map(\.x).reduce(0, +) / CGFloat(n),
            y: centers.map(\.y).reduce(0, +) / CGFloat(n)
        )

        // Look toward the partner, or the middle of the group.
        for index in spots.indices {
            let dx = middle.x - centers[index].x, dy = middle.y - centers[index].y
            let length = max(hypot(dx, dy), 1)
            spots[index].gaze = CGVector(dx: dx / length * 1.6, dy: dy / length * 1.0)
        }

        let edges = n == 2 ? [(0, 1)] : (0..<n).map { ($0, ($0 + 1) % n) }
        for (index, (a, b)) in edges.enumerated() {
            let leftA = usesLeftHand(a, toward: b, in: centers)
            let leftB = usesLeftHand(b, toward: a, in: centers)
            let pA = handPoint(centers[a], left: leftA)
            let pB = handPoint(centers[b], left: leftB)

            // One soft curve from hand to hand that sags away from the group,
            // like arms held loosely; each critter draws its half up to the clasp.
            let mid = CGPoint(x: (pA.x + pB.x) / 2, y: (pA.y + pB.y) / 2)
            let length = max(hypot(pB.x - pA.x, pB.y - pA.y), 1)
            var normal = CGVector(dx: -(pB.y - pA.y) / length, dy: (pB.x - pA.x) / length)
            let outward = (mid.x - middle.x) * normal.dx + (mid.y - middle.y) * normal.dy
            if abs(outward) < 1 ? normal.dy < 0 : outward < 0 {
                normal = CGVector(dx: -normal.dx, dy: -normal.dy)
            }
            let sag = min(7, length * 0.16)
            let control = CGPoint(x: mid.x + normal.dx * sag * 2, y: mid.y + normal.dy * sag * 2)
            let clasp = CGPoint(x: mid.x + normal.dx * sag, y: mid.y + normal.dy * sag)

            let phase = Double(index) / Double(edges.count)
            func grip(from hand: CGPoint) -> MascotGrip {
                MascotGrip(
                    reach: CGVector(dx: clasp.x - hand.x, dy: clasp.y - hand.y),
                    control: CGVector(dx: (control.x - hand.x) / 2, dy: (control.y - hand.y) / 2),
                    phase: phase
                )
            }
            if leftA { spots[a].leftGrip = grip(from: pA) } else { spots[a].rightGrip = grip(from: pA) }
            if leftB { spots[b].leftGrip = grip(from: pB) } else { spots[b].rightGrip = grip(from: pB) }
        }
        return spots
    }

    /// The neighbour further left gets the left hand.
    private static func usesLeftHand(_ index: Int, toward other: Int, in centers: [CGPoint]) -> Bool {
        let n = centers.count
        let me = centers[index]
        guard n > 2 else { return centers[other].x < me.x }
        let prev = (index - 1 + n) % n
        let next = (index + 1) % n
        let prevIsLeft = centers[prev].x < centers[next].x
            || (centers[prev].x == centers[next].x && centers[prev].y < centers[next].y)
        return (other == prev) == prevIsLeft
    }

    private static func handPoint(_ center: CGPoint, left: Bool) -> CGPoint {
        CGPoint(x: center.x + (left ? -handOffset.dx : handOffset.dx), y: center.y + handOffset.dy)
    }
}
