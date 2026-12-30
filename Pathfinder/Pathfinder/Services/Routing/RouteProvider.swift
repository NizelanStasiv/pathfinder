//
//  RouteProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Picks the provider that supports the requested mode.
struct RouteProvider: RouteProviding {
    private let directions: any RouteProviding
    private let transit: any RouteProviding

    init(directions: any RouteProviding, transit: any RouteProviding) {
        self.directions = directions
        self.transit = transit
    }

    func route(from origin: GeoPoint, to destination: GeoPoint, mode: TravelMode) async throws -> TravelRoute {
        let provider = switch mode {
        case .walking, .driving: directions
        case .transit: transit
        }
        return try await provider.route(from: origin, to: destination, mode: mode)
    }
}
