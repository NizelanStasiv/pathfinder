import CoreGraphics
@testable import Pathfinder

/// Small hand-made street maps for routing tests.
enum StreetMapFixtures {

    static func map(
        nodes: [CGPoint],
        edges: [(Int, Int)],
        waypoints: [Int]? = nil,
        size: CGSize = CGSize(width: 1000, height: 1000)
    ) -> StreetMap {
        StreetMap(
            size: size,
            nodes: nodes,
            waypoints: waypoints ?? Array(nodes.indices),
            segments: edges.map { StreetMap.Segment(start: $0.0, end: $0.1, kind: .minor) }
        )
    }

    /// Nodes on a horizontal street, `spacing` apart, starting at (100, 100).
    static func line(count: Int, spacing: CGFloat = 10) -> StreetMap {
        map(
            nodes: (0..<count).map { CGPoint(x: 100 + CGFloat($0) * spacing, y: 100) },
            edges: (1..<count).map { ($0 - 1, $0) }
        )
    }
}
