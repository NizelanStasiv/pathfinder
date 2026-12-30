//
//  OfflineMapStoring.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// The SDK storage behind `MapboxOfflineMapProvider`.
protocol OfflineMapStoring {
    /// Completed and required resource counts. Called on any thread.
    typealias LoadProgress = @Sendable (UInt64, UInt64) -> Void
    /// Called exactly once, on any thread. `nil` means success.
    typealias LoadCompletion = @Sendable (OfflineMapError?) -> Void

    func regions() async throws -> [OfflineMapRegion]
    func loadStylePack(progress: @escaping LoadProgress, completion: @escaping LoadCompletion) -> OfflineLoad
    func loadRegion(
        id: String,
        name: String,
        bounds: OfflineMapBounds,
        progress: @escaping LoadProgress,
        completion: @escaping LoadCompletion
    ) -> OfflineLoad
    /// Removing a region that does not exist succeeds.
    func removeRegion(id: String) async throws
    func removeStylePack() async throws
}
