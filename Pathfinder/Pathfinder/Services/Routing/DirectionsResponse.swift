//
//  DirectionsResponse.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// The part of a Directions API v5 body that the app reads.
nonisolated struct DirectionsResponse: Decodable, Sendable {
    struct Route: Decodable, Sendable {
        struct Geometry: Decodable, Sendable {
            /// GeoJSON order: longitude, latitude.
            let coordinates: [[Double]]
        }

        let geometry: Geometry
        let duration: Double
        let distance: Double?
    }

    let code: String
    let routes: [Route]?
}
