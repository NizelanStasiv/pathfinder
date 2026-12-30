//
//  OfflineMapBounds.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated struct OfflineMapBounds: Equatable, Hashable, Sendable {
    /// Largest area one download may cover, about 32 x 32 km: enough for a city.
    /// Mapbox allows 750 tile packs across all regions by default, and the number
    /// of packs grows with the area (and with latitude, at a given area). This is
    /// a guard, not a pack count: the SDK still reports `tileLimitExceeded`.
    static let maximumAreaSquareKilometres = 1_000.0

    private static let earthRadiusKilometres = 6_371.0

    let southWest: GeoPoint
    let northEast: GeoPoint

    /// Rejects empty, inverted and antimeridian crossing rectangles.
    var isValid: Bool {
        southWest.isValid && northEast.isValid
            && southWest.latitude < northEast.latitude
            && southWest.longitude < northEast.longitude
    }

    /// Area on a sphere. Meaningful only when `isValid`.
    var areaSquareKilometres: Double {
        let radians = Double.pi / 180
        let height = sin(northEast.latitude * radians) - sin(southWest.latitude * radians)
        let width = (northEast.longitude - southWest.longitude) * radians
        return abs(height * width) * Self.earthRadiusKilometres * Self.earthRadiusKilometres
    }

    var isTooLarge: Bool {
        areaSquareKilometres > Self.maximumAreaSquareKilometres
    }
}
