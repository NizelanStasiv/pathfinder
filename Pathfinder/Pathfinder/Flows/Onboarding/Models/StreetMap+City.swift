//
//  StreetMap+City.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import CoreGraphics
import Foundation

/// Deterministic random numbers (SplitMix64), so the city is always the same.
nonisolated struct SeededRandomNumberGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// Layout of the onboarding city. Streets form a slightly rotated and warped
/// lattice with irregular spacing, cut by diagonal boulevards, a river and parks.
nonisolated enum CityLayout {
    static let size = CGSize(width: 1200, height: 1200)

    /// Lattice positions before warping. They overshoot the canvas so that
    /// streets run off its edges.
    static let columns: [CGFloat] = [
        -110, -20, 70, 150, 255, 330, 425, 505, 575, 660, 735, 815, 905, 990, 1075, 1165, 1240, 1320,
    ]
    static let rows: [CGFloat] = [
        -110, -25, 70, 160, 235, 340, 420, 505, 585, 685, 765, 865, 945, 1050, 1130, 1220, 1310,
    ]
    static let majorColumns: Set<Int> = [2, 6, 10, 14]
    static let majorRows: Set<Int> = [3, 6, 13]

    /// Blocks without inner streets, as ranges of lattice indices.
    static let parks: [(columns: ClosedRange<Int>, rows: ClosedRange<Int>)] = [
        (columns: 7...9, rows: 7...9),
        (columns: 12...13, rows: 3...4),
    ]

    static let diagonals: [(column: Int, row: Int, steps: [(Int, Int)])] = [
        // South-west to north-east.
        (column: 0, row: 14, steps: Array(repeating: (1, -1), count: 14)),
        // North-west corner towards the center.
        (column: 1, row: 2, steps: Array(repeating: (1, 1), count: 5)),
    ]

    static let riverWidth: CGFloat = 46
    static let river: [CGPoint] = (0...64).map { step in
        let x = CGFloat(step) * 20 - 40
        return CGPoint(x: x, y: 868 + 42 * sin(x / 170) - 0.13 * (x - 600))
    }

    /// Converts lattice coordinates to map coordinates.
    static func warp(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
        let x = u + 13 * sin(v / 165 + u / 420) + 6 * sin(v / 88 + 1.3)
        let y = v + 17 * sin(u / 185 + 0.7) + 6 * sin(u / 96 + v / 300)
        let angle: CGFloat = -7 * .pi / 180
        let dx = x - size.width / 2
        let dy = y - size.height / 2
        return CGPoint(
            x: size.width / 2 + dx * cos(angle) - dy * sin(angle),
            y: size.height / 2 + dx * sin(angle) + dy * cos(angle)
        )
    }

    static func distanceToRiver(_ point: CGPoint) -> CGFloat {
        zip(river, river.dropFirst())
            .map { point.distance(toSegmentFrom: $0, to: $1) }
            .min() ?? .greatestFiniteMagnitude
    }
}

nonisolated extension CGPoint {
    func distance(toSegmentFrom start: CGPoint, to end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let squaredLength = dx * dx + dy * dy
        guard squaredLength > 0 else { return distance(to: start) }
        let t = min(max(((x - start.x) * dx + (y - start.y) * dy) / squaredLength, 0), 1)
        return distance(to: CGPoint(x: start.x + t * dx, y: start.y + t * dy))
    }
}

nonisolated extension StreetMap {
    static let city = makeCity()

    private static func makeCity() -> StreetMap {
        let columns = CityLayout.columns
        let rows = CityLayout.rows
        var random = SeededRandomNumberGenerator(seed: 2026)
        var nodes: [CGPoint] = []
        var segments: [Segment] = []

        for row in rows {
            for column in columns {
                nodes.append(CityLayout.warp(column, row))
            }
        }
        let latticeNodeCount = nodes.count
        func index(_ column: Int, _ row: Int) -> Int { row * columns.count + column }

        /// Adds a street between two intersections. Intermediate nodes let the
        /// street, and every route on it, follow the warp.
        func connect(_ from: (column: Int, row: Int), _ to: (column: Int, row: Int), kind: StreetKind, pieces: Int) {
            let points = (1..<pieces).map { piece in
                let t = CGFloat(piece) / CGFloat(pieces)
                return CityLayout.warp(
                    columns[from.column] + (columns[to.column] - columns[from.column]) * t,
                    rows[from.row] + (rows[to.row] - rows[from.row]) * t
                )
            }
            let path = [nodes[index(from.column, from.row)]] + points + [nodes[index(to.column, to.row)]]
            let touchesRiver = path.contains {
                CityLayout.distanceToRiver($0) < CityLayout.riverWidth / 2 + 12
            }
            // Only major streets have bridges.
            if touchesRiver && kind == .minor { return }

            var previous = index(from.column, from.row)
            for point in points {
                nodes.append(point)
                segments.append(Segment(start: previous, end: nodes.count - 1, kind: kind))
                previous = nodes.count - 1
            }
            segments.append(Segment(start: previous, end: index(to.column, to.row), kind: kind))
        }

        for row in rows.indices {
            for column in columns.indices {
                // Horizontal street towards the next column.
                if column + 1 < columns.count {
                    let inPark = CityLayout.parks.contains {
                        row > $0.rows.lowerBound && row < $0.rows.upperBound
                            && column >= $0.columns.lowerBound && column < $0.columns.upperBound
                    }
                    let kind: StreetKind = CityLayout.majorRows.contains(row) ? .major : .minor
                    let dropped = kind == .minor && Int.random(in: 0..<100, using: &random) < 7
                    if !inPark && !dropped {
                        connect((column, row), (column + 1, row), kind: kind, pieces: 4)
                    }
                }
                // Vertical street towards the next row.
                if row + 1 < rows.count {
                    let inPark = CityLayout.parks.contains {
                        column > $0.columns.lowerBound && column < $0.columns.upperBound
                            && row >= $0.rows.lowerBound && row < $0.rows.upperBound
                    }
                    let kind: StreetKind = CityLayout.majorColumns.contains(column) ? .major : .minor
                    let dropped = kind == .minor && Int.random(in: 0..<100, using: &random) < 7
                    if !inPark && !dropped {
                        connect((column, row), (column, row + 1), kind: kind, pieces: 4)
                    }
                }
            }
        }

        for diagonal in CityLayout.diagonals {
            var current = (column: diagonal.column, row: diagonal.row)
            for step in diagonal.steps {
                let next = (column: current.column + step.0, row: current.row + step.1)
                guard columns.indices.contains(next.column), rows.indices.contains(next.row) else { break }
                connect(current, next, kind: .major, pieces: 6)
                current = next
            }
        }

        let connected = Set(segments.flatMap { [$0.start, $0.end] })
        return StreetMap(
            size: CityLayout.size,
            nodes: nodes,
            waypoints: (0..<latticeNodeCount).filter { connected.contains($0) },
            segments: segments
        )
    }
}
