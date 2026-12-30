//
//  RoutePathBuilder.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

nonisolated enum RoutePathBuilder {
    /// A path through `points` with corners rounded by quadratic Bezier curves.
    /// The radius never exceeds half of an adjacent segment, so the path stays
    /// close to the original polyline.
    static func path(through points: [CGPoint], cornerRadius: CGFloat) -> Path {
        var path = Path()
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: first)
        guard points.count > 1 else { return path }

        for index in points.indices.dropFirst().dropLast() {
            let corner = points[index]
            let entry = point(from: corner, towards: points[index - 1], distance: cornerRadius)
            let exit = point(from: corner, towards: points[index + 1], distance: cornerRadius)
            path.addLine(to: entry)
            path.addQuadCurve(to: exit, control: corner)
        }
        path.addLine(to: last)
        return path
    }

    private static func point(from start: CGPoint, towards end: CGPoint, distance: CGFloat) -> CGPoint {
        let length = start.distance(to: end)
        guard length > 0 else { return start }
        let t = min(distance, length / 2) / length
        return CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
    }
}
