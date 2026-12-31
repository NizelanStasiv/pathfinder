//
//  InertRouteHistoryStore.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation

/// Stands in where Firebase and defaults must not be touched: unit test host and previews.
struct InertRouteHistoryStore: RouteHistoryStoring {
    func isSavingEnabled(for userID: String) -> Bool { false }

    func hasChosenSaving(for userID: String) -> Bool { false }

    func setSavingEnabled(_ isEnabled: Bool, for userID: String) {}

    func clearPreference(for userID: String) {}

    func savingActivations(for userID: String) -> Int { 0 }

    func save(
        _ route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        for userID: String
    ) async throws -> RouteHistoryWrite {
        .skipped
    }

    func entries(for userID: String, limit: Int) -> AsyncThrowingStream<RouteHistoryPage, any Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func usage(for userID: String) async throws -> RouteHistoryUsage { RouteHistoryUsage() }

    func trim(to limit: Int, keeping id: UUID, for userID: String) async throws {}

    func delete(id: UUID, for userID: String) async throws {}

    func deleteAll(for userID: String) async throws {}
}
