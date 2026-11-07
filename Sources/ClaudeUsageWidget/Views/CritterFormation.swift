import CoreGraphics

/// Where each critter stands when several accounts are shown, and who holds whose hand.
/// Two stand side by side holding hands. Three: that pair, with the third just above
/// them. Four: two such pairs, one above the other. Critters look at their partner
/// and toward the other row.
enum CritterFormation {
    static let maxCritters = 4

    struct Spot {
        /// Center of the critter (not its pill), in unscaled points.
        var center: CGPoint
        /// Pill and plan go above the critter (top row), keeping the group compact.
        var labelsAbove = false
        var leftGrip: MascotGrip?
        var rightGrip: MascotGrip?
        /// Where the eyes rest, in stage points.
        var gaze: CGVector = .zero
    }

    /// Hands sit 28 pt either side of the critter's center, 1 pt below it.
    private static let handOffset = CGVector(dx: 28, dy: 1)
    /// Half the distance between partners: close enough for a short, gentle clasp.
    private static let pairHalfWidth: CGFloat = 36
    /// Distance between rows: the top row's feet clear the bottom row's heads.
    private static let rowGap: CGFloat = 54

    static func spots(count: Int) -> [Spot] {
        let n = min(max(count, 1), maxCritters)
        let w = pairHalfWidth, h = rowGap
        // Positions, plus the (left, right) pairs that hold hands.
        let (centers, pairs): ([CGPoint], [(Int, Int)]) = switch n {
        case 1: ([.zero], [])
        case 2: ([CGPoint(x: -w, y: 0), CGPoint(x: w, y: 0)], [(0, 1)])
        case 3: ([CGPoint(x: 0, y: 0), CGPoint(x: -w, y: h), CGPoint(x: w, y: h)], [(1, 2)])
        default: ([CGPoint(x: -w, y: 0), CGPoint(x: w, y: 0), CGPoint(x: -w, y: h), CGPoint(x: w, y: h)], [(0, 1), (2, 3)])
        }
        let rows = Set(centers.map(\.y)).count
        var spots = centers.map { Spot(center: $0, labelsAbove: rows > 1 && $0.y == 0) }

        // Eyes: toward the partner, and a little toward the other row.
        for index in spots.indices {
            let partner = pairs.first { $0.0 == index || $0.1 == index }
            var dx: CGFloat = 0
            if let partner { dx = partner.0 == index ? 1.6 : -1.6 }
            var dy: CGFloat = 0
            if rows > 1 { dy = centers[index].y == 0 ? (partner == nil ? 1.2 : 0.7) : -0.7 }
            spots[index].gaze = CGVector(dx: dx, dy: dy)
        }

        for (index, (left, right)) in pairs.enumerated() {
            let pA = CGPoint(x: centers[left].x + handOffset.dx, y: centers[left].y + handOffset.dy)
            let pB = CGPoint(x: centers[right].x - handOffset.dx, y: centers[right].y + handOffset.dy)
            // One soft curve from hand to hand, sagging a little like arms held loosely;
            // each critter draws its half up to the clasp in the middle.
            let mid = CGPoint(x: (pA.x + pB.x) / 2, y: (pA.y + pB.y) / 2)
            let sag = min(7, (pB.x - pA.x) * 0.16)
            let control = CGPoint(x: mid.x, y: mid.y + sag * 2)
            let clasp = CGPoint(x: mid.x, y: mid.y + sag)
            let phase = Double(index) / Double(max(pairs.count, 1))
            func grip(from hand: CGPoint) -> MascotGrip {
                MascotGrip(
                    reach: CGVector(dx: clasp.x - hand.x, dy: clasp.y - hand.y),
                    control: CGVector(dx: (control.x - hand.x) / 2, dy: (control.y - hand.y) / 2),
                    phase: phase
                )
            }
            spots[left].rightGrip = grip(from: pA)
            spots[right].leftGrip = grip(from: pB)
        }
        return spots
    }
}
