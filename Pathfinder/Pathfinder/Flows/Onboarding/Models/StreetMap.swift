//
//  StreetMap.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//
//  Street graph in map coordinates (origin at the top left). The app routes
//  over it, and Tools/GenerateOnboardingMap draws the OnboardingMap asset from
//  it. Regenerate the asset after every change to the geometry.
//

import CoreGraphics
import Foundation

nonisolated struct StreetMap: Sendable {
    enum StreetKind: Sendable {
        case major
        case minor

        var width: CGFloat {
            switch self {
            case .major: 22
            case .minor: 12
            }
        }
    }

    struct Segment: Sendable {
        let start: Int
        let end: Int
        let kind: StreetKind
    }

    struct Neighbor: Sendable {
        let node: Int
        let length: CGFloat
    }

    let size: CGSize
    let nodes: [CGPoint]
    /// Nodes where a journey may start or end.
    let waypoints: [Int]
    let segments: [Segment]
    let neighbors: [[Neighbor]]

    /// Segments that reference a node outside `nodes` are ignored.
    init(size: CGSize, nodes: [CGPoint], waypoints: [Int], segments: [Segment]) {
        let validSegments = segments.filter {
            nodes.indices.contains($0.start) && nodes.indices.contains($0.end) && $0.start != $0.end
        }
        var neighbors = [[Neighbor]](repeating: [], count: nodes.count)
        for segment in validSegments {
            let length = nodes[segment.start].distance(to: nodes[segment.end])
            neighbors[segment.start].append(Neighbor(node: segment.end, length: length))
            neighbors[segment.end].append(Neighbor(node: segment.start, length: length))
        }

        self.size = size
        self.nodes = nodes
        self.waypoints = waypoints.filter { nodes.indices.contains($0) }
        self.segments = validSegments
        self.neighbors = neighbors
    }
}

nonisolated extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(other.x - x, other.y - y)
    }
}
