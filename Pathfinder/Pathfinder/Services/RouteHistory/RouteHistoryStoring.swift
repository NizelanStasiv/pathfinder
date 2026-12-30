//
//  RouteHistoryStoring.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation

/// What the saved history of one user takes up on the device.
nonisolated struct RouteHistoryUsage: Equatable, Sendable {
    var count = 0
    /// Sum of the record file sizes.
    var sizeInBytes: Int64 = 0
}

/// The route history, kept on this device only and separately for each user.
protocol RouteHistoryStoring {
    /// `false` until the user opts in: routes are location data.
    func isSavingEnabled(for userID: String) -> Bool
    /// Turning saving off keeps what is already stored.
    func setSavingEnabled(_ isEnabled: Bool, for userID: String)
    /// Does nothing while saving is off. The same `id` replaces the earlier entry.
    /// Then removes the oldest records above `limit`, but never the saved one;
    /// `nil` removes nothing. A failure to remove them is not thrown.
    func save(
        _ route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        for userID: String,
        limit: Int?
    ) async throws
    func usage(for userID: String) async throws -> RouteHistoryUsage
    /// Removes the user's records and preference. Succeeds if there are none.
    func deleteAll(for userID: String) async throws
}
