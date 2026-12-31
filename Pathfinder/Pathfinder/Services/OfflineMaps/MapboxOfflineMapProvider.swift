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
    /// `nil` for a store that needs no token.
    private let tokens: (any MapboxTokenProviding)?
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "OfflineMaps")
    /// One at a time: a second load of the shared style pack would cancel the first.
    private var current: OfflineDownload?

    init(
        store: any OfflineMapStoring = MapboxOfflineStore(),
        tokens: (any MapboxTokenProviding)? = nil
    ) {
        self.store = store
        self.tokens = tokens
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

        // The SDK needs the token before a load starts.
        if let tokens, tokens.currentToken == nil {
            Task {
                do {
                    _ = try await tokens.token()
                } catch {
                    download.fail(error as? MapboxTokenError == .network ? .network : .unknown)
                    return
                }
                // It may have been cancelled or removed meanwhile.
                guard !download.isFinished else { return }
                startLoads(of: download, name: name, bounds: bounds)
            }
        } else {
            // A cached token may be outdated: refresh it without delaying the load.
            tokens?.prefetch()
            startLoads(of: download, name: name, bounds: bounds)
        }
        return stream
    }

    private func startLoads(of download: OfflineDownload, name: String, bounds: OfflineMapBounds) {
        download.attach(store.loadStylePack(
            progress: { download.update(.stylePack, completed: $0, required: $1) },
            completion: { download.complete(.stylePack, error: $0) }
        ))
        download.attach(store.loadRegion(
            id: download.regionID,
            name: name,
            bounds: bounds,
            progress: { download.update(.region, completed: $0, required: $1) },
            completion: { download.complete(.region, error: $0) }
        ))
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
