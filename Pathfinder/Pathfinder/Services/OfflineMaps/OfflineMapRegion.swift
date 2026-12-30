//
//  OfflineMapRegion.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

nonisolated struct OfflineMapRegion: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    /// Tile data only, the shared style pack is not included.
    let sizeInBytes: Int64?
    let isComplete: Bool
    /// `nil` when the stored metadata is missing or malformed.
    let bounds: OfflineMapBounds?
}
