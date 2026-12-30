//
//  LocationProviding.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

nonisolated enum LocationAuthorization: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted
}

nonisolated struct LocationSnapshot: Equatable, Sendable {
    var authorization: LocationAuthorization = .notDetermined
    /// `true` when the user turned Precise Location off.
    var isAccuracyReduced = false
    /// `nil` without authorization or before the first fix.
    var location: GeoPoint?
}

protocol LocationProviding {
    /// Yields the current snapshot at once, then every change.
    /// Location updates run only while a consumer is iterating.
    func updates() -> AsyncStream<LocationSnapshot>

    /// Asks for when-in-use access. Does nothing if the user already answered.
    func requestAuthorization()
}
