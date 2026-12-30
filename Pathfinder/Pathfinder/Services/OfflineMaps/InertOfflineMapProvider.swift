//
//  InertOfflineMapProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Stands in where Mapbox storage must not be touched: unit test host and previews.
struct InertOfflineMapProvider: OfflineMapProviding {
    func regions() async throws -> [OfflineMapRegion] { [] }

    func download(name: String, bounds: OfflineMapBounds) -> AsyncThrowingStream<Double, any Error> {
        AsyncThrowingStream { $0.finish(throwing: OfflineMapError.unknown) }
    }

    func remove(_ regionID: OfflineMapRegion.ID) async throws {
        throw OfflineMapError.unknown
    }
}
