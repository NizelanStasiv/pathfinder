//
//  MapViewportTransform.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import CoreGraphics

/// Centered aspect-fill mapping between map and view coordinates. It matches
/// the way the map image is laid out on the launch screen and in onboarding.
nonisolated struct MapViewportTransform: Equatable {
    let scale: CGFloat
    let offset: CGPoint

    /// Returns `nil` when either size is empty.
    init?(mapSize: CGSize, viewSize: CGSize) {
        guard mapSize.width > 0, mapSize.height > 0, viewSize.width > 0, viewSize.height > 0 else {
            return nil
        }
        scale = max(viewSize.width / mapSize.width, viewSize.height / mapSize.height)
        offset = CGPoint(
            x: (viewSize.width - mapSize.width * scale) / 2,
            y: (viewSize.height - mapSize.height * scale) / 2
        )
    }

    func viewPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * scale + offset.x, y: point.y * scale + offset.y)
    }

    func mapRect(_ rect: CGRect) -> CGRect {
        CGRect(
            x: (rect.minX - offset.x) / scale,
            y: (rect.minY - offset.y) / scale,
            width: rect.width / scale,
            height: rect.height / scale
        )
    }
}
