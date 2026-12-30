//
//  MapboxOfflineStore.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import MapboxMaps

/// Thin wrapper over `OfflineManager` and the default `TileStore`, which is the
/// one the map reads from.
final class MapboxOfflineStore: OfflineMapStoring {
    /// Up to 16 keeps street names and footpaths, which city walking needs.
    /// 0...16 matches the SDK tile batches and its offline example.
    private static let zoomRange: ClosedRange<UInt8> = 0...16

    private lazy var offlineManager = OfflineManager()
    private lazy var tileStore = TileStore.default

    func regions() async throws -> [OfflineMapRegion] {
        let tileRegions: [TileRegion] = try await withCheckedThrowingContinuation { continuation in
            tileStore.allTileRegions { result in
                continuation.resume(with: result.mapError { OfflineMapError($0) })
            }
        }

        var regions: [OfflineMapRegion] = []
        for tileRegion in tileRegions {
            let metadata = await metadata(of: tileRegion.id)
            regions.append(OfflineMapRegion(
                id: tileRegion.id,
                name: metadata.name ?? String(localized: "Offline region"),
                sizeInBytes: Int64(clamping: tileRegion.completedResourceSize),
                isComplete: tileRegion.requiredResourceCount > 0
                    && tileRegion.completedResourceCount >= tileRegion.requiredResourceCount,
                bounds: metadata.bounds
            ))
        }
        return regions.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func loadStylePack(progress: @escaping LoadProgress, completion: @escaping LoadCompletion) -> OfflineLoad {
        guard let options = StylePackLoadOptions(glyphsRasterizationMode: .ideographsRasterizedLocally) else {
            completion(.unknown)
            return OfflineLoad {}
        }
        // Mapbox cancellation is thread safe, the protocol just is not Sendable.
        nonisolated(unsafe) let load = offlineManager.loadStylePack(
            for: MapConfiguration.styleURI,
            loadOptions: options,
            progress: { progress($0.completedResourceCount, $0.requiredResourceCount) },
            completion: { result in
                switch result {
                case .success: completion(nil)
                case let .failure(error): completion(OfflineMapError(error))
                }
            }
        )
        return OfflineLoad { load.cancel() }
    }

    func loadRegion(
        id: String,
        name: String,
        bounds: OfflineMapBounds,
        progress: @escaping LoadProgress,
        completion: @escaping LoadCompletion
    ) -> OfflineLoad {
        let descriptor = offlineManager.createTilesetDescriptor(for: TilesetDescriptorOptions(
            styleURI: MapConfiguration.styleURI,
            zoomRange: Self.zoomRange,
            tilesets: nil
        ))
        guard let options = TileRegionLoadOptions(
            geometry: Self.geometry(of: bounds),
            descriptors: [descriptor],
            metadata: OfflineRegionMetadata(name: name, bounds: bounds).jsonObject
        ) else {
            completion(.unknown)
            return OfflineLoad {}
        }
        // Mapbox cancellation is thread safe, the protocol just is not Sendable.
        nonisolated(unsafe) let load = tileStore.loadTileRegion(
            forId: id,
            loadOptions: options,
            progress: { progress($0.completedResourceCount, $0.requiredResourceCount) },
            completion: { result in
                switch result {
                case .success: completion(nil)
                case let .failure(error): completion(OfflineMapError(error))
                }
            }
        )
        return OfflineLoad { load.cancel() }
    }

    func removeRegion(id: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            tileStore.removeRegion(forId: id) { result in
                switch result {
                case .success:
                    continuation.resume()
                case let .failure(error):
                    if case TileRegionError.doesNotExist = error {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: OfflineMapError(error))
                    }
                }
            }
        }
    }

    func removeStylePack() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            offlineManager.removeStylePack(for: MapConfiguration.styleURI) { result in
                switch result {
                case .success:
                    continuation.resume()
                case let .failure(error):
                    if case StylePackError.doesNotExist = error {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: OfflineMapError(error))
                    }
                }
            }
        }
    }

    /// Unreadable metadata must not hide a region: it could not be removed then.
    private func metadata(of regionID: String) async -> OfflineRegionMetadata {
        await withCheckedContinuation { continuation in
            tileStore.tileRegionMetadata(forId: regionID) { result in
                continuation.resume(returning: OfflineRegionMetadata(jsonObject: try? result.get()))
            }
        }
    }

    private static func geometry(of bounds: OfflineMapBounds) -> Geometry {
        let southWest = bounds.southWest.coordinate
        let northEast = bounds.northEast.coordinate
        let southEast = CLLocationCoordinate2D(latitude: southWest.latitude, longitude: northEast.longitude)
        let northWest = CLLocationCoordinate2D(latitude: northEast.latitude, longitude: southWest.longitude)
        return .polygon(Polygon([[southWest, southEast, northEast, northWest, southWest]]))
    }
}
