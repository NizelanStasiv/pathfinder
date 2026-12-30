//
//  MapCameraCommand.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// A one-time camera move that the view applies and then acknowledges.
nonisolated struct MapCameraCommand: Equatable, Identifiable, Sendable {
    enum Target: Equatable, Sendable {
        case followUser
        case center(GeoPoint, zoom: Double)
        /// Shows all the points. Never empty.
        case fit([GeoPoint])
    }

    let id: Int
    let target: Target
}
