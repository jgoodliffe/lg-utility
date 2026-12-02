import Foundation

/// Maps a reference display's brightness (0...1) to an LG brightness (0...100).
///
/// Starts as a straight line and bends through every point the user teaches it by
/// adjusting the LG while sync is on. The curve is kept non-decreasing.
public struct BrightnessCurve: Codable, Equatable, Sendable {
    public struct Point: Codable, Equatable, Sendable {
        public var reference: Double
        public var target: Double

        public init(reference: Double, target: Double) {
            self.reference = reference
            self.target = target
        }
    }

    /// Learned points closer together than this (in reference brightness) replace each other.
    public static let mergeDistance = 0.08

    public private(set) var points: [Point] = []

    public init() {}

    public func target(for reference: Double) -> Double {
        let x = min(max(reference, 0), 1)
        let anchors = self.anchors
        guard let first = anchors.first, let last = anchors.last else { return x * 100 }
        if x <= first.reference { return first.target }
        if x >= last.reference { return last.target }
        for i in 1..<anchors.count where x <= anchors[i].reference {
            let left = anchors[i - 1], right = anchors[i]
            let t = (x - left.reference) / (right.reference - left.reference)
            return left.target + t * (right.target - left.target)
        }
        return last.target
    }

    public mutating func learn(reference: Double, target: Double) {
        let point = Point(reference: min(max(reference, 0), 1), target: min(max(target, 0), 100))
        points.removeAll { abs($0.reference - point.reference) < Self.mergeDistance }
        // Drop older points that would make the curve go down as the room gets brighter.
        points.removeAll {
            ($0.reference < point.reference && $0.target > point.target)
                || ($0.reference > point.reference && $0.target < point.target)
        }
        points.append(point)
        points.sort { $0.reference < $1.reference }
    }

    public mutating func reset() {
        points = []
    }

    /// Learned points plus the default end points (0 → 0, 1 → 100) where the user
    /// has not taught anything nearby.
    private var anchors: [Point] {
        var anchors = points
        if (anchors.first?.reference ?? 1) >= Self.mergeDistance {
            anchors.insert(Point(reference: 0, target: 0), at: 0)
        }
        if (anchors.last?.reference ?? 0) <= 1 - Self.mergeDistance {
            anchors.append(Point(reference: 1, target: 100))
        }
        return anchors
    }
}
