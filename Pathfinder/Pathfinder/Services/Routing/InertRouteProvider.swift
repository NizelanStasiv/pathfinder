//
//  InertRouteProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Stands in where the network must not be reached: unit test host and previews.
struct InertRouteProvider: RouteProviding {
    func route(from origin: GeoPoint, to destination: GeoPoint, mode: TravelMode) async throws -> TravelRoute {
        throw RouteError.notConfigured
    }
}
