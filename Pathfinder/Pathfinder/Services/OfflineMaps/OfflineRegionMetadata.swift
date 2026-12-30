//
//  OfflineRegionMetadata.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// JSON stored with a tile region. Keys are persisted on devices: only add new
/// optional ones.
nonisolated struct OfflineRegionMetadata: Equatable, Sendable {
    private enum Key {
        static let name = "name"
        static let south = "south"
        static let west = "west"
        static let north = "north"
        static let east = "east"
    }

    let name: String?
    let bounds: OfflineMapBounds?

    init(name: String?, bounds: OfflineMapBounds?) {
        self.name = name
        self.bounds = bounds
    }

    init(jsonObject: Any?) {
        let values = jsonObject as? [String: Any] ?? [:]
        name = values[Key.name] as? String

        guard let south = values[Key.south] as? Double,
              let west = values[Key.west] as? Double,
              let north = values[Key.north] as? Double,
              let east = values[Key.east] as? Double
        else {
            bounds = nil
            return
        }
        let stored = OfflineMapBounds(
            southWest: GeoPoint(latitude: south, longitude: west),
            northEast: GeoPoint(latitude: north, longitude: east)
        )
        bounds = stored.isValid ? stored : nil
    }

    var jsonObject: [String: Any] {
        var values: [String: Any] = [:]
        values[Key.name] = name
        values[Key.south] = bounds?.southWest.latitude
        values[Key.west] = bounds?.southWest.longitude
        values[Key.north] = bounds?.northEast.latitude
        values[Key.east] = bounds?.northEast.longitude
        return values
    }
}
