//
//  RouteGradient.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import CoreGraphics

/// How the travelled route changes color. Positions and progress are shares of
/// the route length, from 0 to 1.
nonisolated enum RouteGradient {
    /// Longest slice of the route that is drawn in a single color, in points.
    static let pieceLength: CGFloat = 4

    /// The mix from brand light (0) to brand dark (1) at `position` when the user
    /// is at `progress`. It grows with the distance behind the user.
    static func darkness(at position: Double, progress: Double) -> Double {
        min(max(progress - position, 0), 1)
    }

    static func pieceCount(forLength length: CGFloat) -> Int {
        guard length.isFinite, length > 0 else { return 1 }
        return Int((length / pieceLength).rounded(.up))
    }
}
