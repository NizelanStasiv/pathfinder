//
//  RouteHistoryStoring.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation

/// What the whole saved history of one user takes up on the server.
nonisolated struct RouteHistoryUsage: Equatable, Sendable {
    var count = 0
    /// Sum of the stored `sizeInBytes` estimates, see `RouteHistoryDocument`.
    var sizeInBytes: Int64 = 0
}

/// One saved path.
nonisolated struct RouteHistoryEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    /// An estimate until the server confirms the write.
    let savedAt: Date
    let destination: GeoPoint
    let route: TravelRoute
}

/// The newest entries, newest first.
nonisolated struct RouteHistoryPage: Equatable, Sendable {
    var entries: [RouteHistoryEntry] = []
    /// Older entries exist beyond the requested limit.
    var hasMore = false
}

nonisolated enum RouteHistoryError: Error, Equatable {
    /// The server did not answer.
    case offline
    case failed
    /// The route can never be stored, so trying again is pointless.
    case unsupportedRoute
}

/// What `save` did, known as soon as the write is queued.
struct RouteHistoryWrite {
    /// `false` when nothing was written: saving is off or paths are being removed.
    let isQueued: Bool
    private let answer: () async throws -> Void

    static let skipped = RouteHistoryWrite(isQueued: false, answer: {})

    /// `confirmation` answers for the server, see `confirmation()`.
    static func queued(confirmation: @escaping () async throws -> Void = {}) -> RouteHistoryWrite {
        RouteHistoryWrite(isQueued: true, answer: confirmation)
    }

    /// Gives the server a short time to answer. Throws `RouteHistoryError.failed`
    /// if it rejects the write in that time. No answer, as offline, is success.
    /// Call once.
    func confirmation() async throws {
        try await answer()
    }
}

/// The route history, kept in Firestore separately for each user.
protocol RouteHistoryStoring {
    /// `false` until the user opts in: routes are location data.
    func isSavingEnabled(for userID: String) -> Bool
    /// `false` while the user has never turned saving on or off.
    func hasChosenSaving(for userID: String) -> Bool
    /// Turning saving off keeps what is already stored.
    func setSavingEnabled(_ isEnabled: Bool, for userID: String)
    /// Forgets the choice, leaving it undecided, for a deleted account. Stored paths are not touched.
    func clearPreference(for userID: String)
    /// How often saving was turned on since launch, so that "off and on again"
    /// can be noticed afterwards.
    func savingActivations(for userID: String) -> Int
    /// Does nothing while saving is off. The same `id` replaces the earlier entry.
    /// Returns once the write is queued, without waiting for the server.
    /// Throws `RouteHistoryError.unsupportedRoute` if the route cannot be stored.
    func save(
        _ route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        for userID: String
    ) async throws -> RouteHistoryWrite
    /// Live pages, including local changes not yet confirmed by the server.
    /// Listening stops when the consuming task is cancelled.
    func entries(for userID: String, limit: Int) -> AsyncThrowingStream<RouteHistoryPage, any Error>
    /// Counts all paths on the server. Throws `RouteHistoryError.offline` when unreachable.
    func usage(for userID: String) async throws -> RouteHistoryUsage
    /// Removes the oldest paths above `limit` on the server, but never `id`.
    /// Removes nothing unless the server has `id`, saving is on and no removal
    /// of all paths is running. May leave some of the excess for a later call.
    /// Throws `RouteHistoryError.offline` when the server is unreachable.
    func trim(to limit: Int, keeping id: UUID, for userID: String) async throws
    /// The entry leaves the stream at once, also offline. Throws only if the
    /// server rejects the deletion soon enough to be reported.
    func delete(id: UUID, for userID: String) async throws
    /// Removes every path on the server and keeps the saving preference.
    /// Throws `RouteHistoryError.offline` when the server is unreachable.
    func deleteAll(for userID: String) async throws
}
