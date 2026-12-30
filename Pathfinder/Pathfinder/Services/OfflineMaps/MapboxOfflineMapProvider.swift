//
//  MapboxOfflineMapProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation
import os

/// Offline regions on top of the Mapbox style pack and tile store.
final class MapboxOfflineMapProvider: OfflineMapProviding {
    private let store: any OfflineMapStoring
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "OfflineMaps")
    /// One at a time: a second load of the shared style pack would cancel the first.
    private var current: OfflineDownload?

    init(store: any OfflineMapStoring = MapboxOfflineStore()) {
        self.store = store
    }

    private var activeDownload: OfflineDownload? {
        current.flatMap { $0.isFinished ? nil : $0 }
    }

    func regions() async throws -> [OfflineMapRegion] {
        do {
            let regions = try await store.regions()
            let activeID = activeDownload?.regionID
            return regions.filter { $0.id != activeID }
        } catch {
            throw OfflineMapError(error)
        }
    }

    func download(name: String, bounds: OfflineMapBounds) -> AsyncThrowingStream<Double, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Double.self, throwing: (any Error).self)

        if let error = rejection(of: bounds) {
            continuation.finish(throwing: error)
            return stream
        }

        let regionID = UUID().uuidString
        // An unfinished region cannot be resumed, so it is not kept.
        let download = OfflineDownload(regionID: regionID, continuation: continuation) { [weak self] in
            Task { @MainActor in await self?.discard(regionID) }
        }
        current = download
        continuation.onTermination = { termination in
            if case .cancelled = termination {
                download.cancel()
            }
        }
        continuation.yield(0)

        download.attach(store.loadStylePack(
            progress: { download.update(.stylePack, completed: $0, required: $1) },
            completion: { download.complete(.stylePack, error: $0) }
        ))
        download.attach(store.loadRegion(
            id: regionID,
            name: name,
            bounds: bounds,
            progress: { download.update(.region, completed: $0, required: $1) },
            completion: { download.complete(.region, error: $0) }
        ))
        return stream
    }

    func remove(_ regionID: OfflineMapRegion.ID) async throws {
        if let download = activeDownload, download.regionID == regionID {
            download.fail(.cancelled)
        }
        do {
            try await store.removeRegion(id: regionID)
        } catch {
            throw OfflineMapError(error)
        }
        await removeUnusedStylePack()
    }

    private func rejection(of bounds: OfflineMapBounds) -> OfflineMapError? {
        if !bounds.isValid { return .invalidBounds }
        if bounds.isTooLarge { return .regionTooLarge }
        if activeDownload != nil { return .downloadInProgress }
        return nil
    }

    private func discard(_ regionID: String) async {
        do {
            try await store.removeRegion(id: regionID)
        } catch {
            // The region stays listed as incomplete, so the user can remove it.
            log("Partial region removal failed", error)
            return
        }
        await removeUnusedStylePack()
    }

    /// The style pack is shared, so it goes only with the last region. A failure
    /// leaves unused data on disk and does not fail the region removal.
    private func removeUnusedStylePack() async {
        do {
            let isEmpty = try await store.regions().isEmpty
            // Checked after the await: a download may have started meanwhile.
            guard isEmpty, activeDownload == nil else { return }
            try await store.removeStylePack()
        } catch {
            log("Style pack removal failed", error)
        }
    }

    private func log(_ message: StaticString, _ error: any Error) {
        let reason = String(describing: OfflineMapError(error))
        logger.error("\(message, privacy: .public): \(reason, privacy: .public)")
    }
}
