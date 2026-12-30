//
//  OfflineMapProviding.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

protocol OfflineMapProviding {
    /// Stored regions, without the one being downloaded.
    /// Every thrown error is an `OfflineMapError`.
    func regions() async throws -> [OfflineMapRegion]

    /// Starts at once and yields progress from 0 to 1. Every thrown error is an
    /// `OfflineMapError`. Cancel the consuming task to cancel the download: the
    /// loop then ends without an error, so check `Task.isCancelled` after it.
    func download(name: String, bounds: OfflineMapBounds) -> AsyncThrowingStream<Double, any Error>

    /// Every thrown error is an `OfflineMapError`.
    func remove(_ regionID: OfflineMapRegion.ID) async throws
}
