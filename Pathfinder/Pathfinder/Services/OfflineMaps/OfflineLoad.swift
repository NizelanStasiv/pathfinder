//
//  OfflineLoad.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// A started load. A bare closure loses `@Sendable` when it is returned through
/// `any OfflineMapStoring`, hence the wrapper.
nonisolated struct OfflineLoad: Sendable {
    let cancel: @Sendable () -> Void
}
