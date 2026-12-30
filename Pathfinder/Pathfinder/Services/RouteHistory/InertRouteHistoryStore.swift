//
//  InertRouteHistoryStore.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation

/// Stands in where disk and defaults must not be touched: unit test host and previews.
struct InertRouteHistoryStore: RouteHistoryStoring {
    func isSavingEnabled(for userID: String) -> Bool { false }

    func setSavingEnabled(_ isEnabled: Bool, for userID: String) {}

    func save(
        _ route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        for userID: String,
        limit: Int?
    ) async throws {}

    func usage(for userID: String) async throws -> RouteHistoryUsage { RouteHistoryUsage() }

    func deleteAll(for userID: String) async throws {}
}
