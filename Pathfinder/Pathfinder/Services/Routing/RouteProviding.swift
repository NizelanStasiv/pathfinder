//
//  RouteProviding.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

protocol RouteProviding {
    /// Every thrown error is a `RouteError`.
    func route(from origin: GeoPoint, to destination: GeoPoint, mode: TravelMode) async throws -> TravelRoute
}
