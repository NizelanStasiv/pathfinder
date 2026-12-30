//
//  FreeTransitCity.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import CoreLocation
import Foundation

/// The cities with public transport routes without a subscription.
nonisolated enum FreeTransitCity: CaseIterable, Sendable {
    case kyiv
    case newYork

    /// In metres from the centre. It covers all five boroughs of New York and
    /// the airports of Kyiv, and also some of the suburbs of both cities.
    static let radius: CLLocationDistance = 35_000

    var name: String {
        switch self {
        case .kyiv:
            String(localized: "Kyiv")
        case .newYork:
            String(localized: "New York")
        }
    }

    var centre: GeoPoint {
        switch self {
        case .kyiv:
            GeoPoint(latitude: 50.4501, longitude: 30.5234)
        case .newYork:
            GeoPoint(latitude: 40.7128, longitude: -74.0060)
        }
    }

    func contains(_ point: GeoPoint) -> Bool {
        guard point.isValid else { return false }
        let middle = CLLocation(latitude: centre.latitude, longitude: centre.longitude)
        let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
        return location.distance(from: middle) <= Self.radius
    }

    /// A trip is free only when both ends are inside the same city.
    static func isFreeTrip(from origin: GeoPoint, to destination: GeoPoint) -> Bool {
        allCases.contains { $0.contains(origin) && $0.contains(destination) }
    }
}
