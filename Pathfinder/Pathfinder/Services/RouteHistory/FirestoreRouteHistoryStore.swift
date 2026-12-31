//
//  FirestoreRouteHistoryStore.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import CryptoKit
import FirebaseFirestore
import os

private final class SavingActivations {
    var counts: [String: Int] = [:]
}

/// `RouteHistoryStoring` over `users/{uid}/paths`, see `RouteHistoryDocument`.
/// The saving preference stays on this device.
struct FirestoreRouteHistoryStore: RouteHistoryStoring {
    private static let timeout = Duration.seconds(10)
    /// How long a write or deletion waits for a rejection before it counts as queued.
    private static let rejectionTimeout = Duration.seconds(3)
    /// Paths removed by one `trim` at most, as whole documents are downloaded.
    private static let trimBatchSize = 50

    private let database: Firestore
    private let defaults: UserDefaults
    private let gate: RouteHistoryWriteGate
    /// Shared by the copies of this store.
    private let activations = SavingActivations()
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "RouteHistory")

    init(
        database: Firestore = Firestore.firestore(),
        defaults: UserDefaults = .standard,
        gate: RouteHistoryWriteGate = .shared
    ) {
        self.database = database
        self.defaults = defaults
        self.gate = gate
    }

    func isSavingEnabled(for userID: String) -> Bool {
        defaults.bool(forKey: Self.preferenceKey(for: userID))
    }

    func hasChosenSaving(for userID: String) -> Bool {
        defaults.object(forKey: Self.preferenceKey(for: userID)) != nil
    }

    func setSavingEnabled(_ isEnabled: Bool, for userID: String) {
        if isEnabled, !isSavingEnabled(for: userID) {
            activations.counts[userID, default: 0] += 1
        }
        defaults.set(isEnabled, forKey: Self.preferenceKey(for: userID))
    }

    func savingActivations(for userID: String) -> Int {
        activations.counts[userID, default: 0]
    }

    func clearPreference(for userID: String) {
        defaults.removeObject(forKey: Self.preferenceKey(for: userID))
    }

    /// Keeps the user id itself out of the defaults. Not the key of the former
    /// local store: that consent was for keeping routes on the device only.
    nonisolated static func preferenceKey(for userID: String) -> String {
        let digest = SHA256.hash(data: Data(userID.utf8)).map { String(format: "%02x", $0) }.joined()
        return "routeHistory.isCloudSavingEnabled.\(digest)"
    }

    /// Encodes off the main actor. Calls with the same id reach Firestore in
    /// order only if each one is awaited before the next, as the caller does.
    func save(
        _ route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        for userID: String
    ) async throws -> RouteHistoryWrite {
        guard isSavingEnabled(for: userID), !gate.isBlocked(userID) else { return .skipped }
        let generation = gate.generation(of: userID)
        let fields: [String: Any]
        do {
            fields = try await Self.fields(for: route, id: id, destination: destination, userID: userID)
        } catch {
            log(error, operation: "Save")
            // Building the document fails only for a route it cannot hold.
            throw RouteHistoryError.unsupportedRoute
        }
        // Checked again, with no suspension before the write: saving may have
        // been turned off, or a removal begun, while the route was encoded.
        guard isSavingEnabled(for: userID), !gate.isBlocked(userID),
              gate.generation(of: userID) == generation
        else { return .skipped }

        // Queued before returning, so a removal that begins later finds it among
        // the pending writes and deletes it.
        let answers = queue(fields, to: paths(of: userID).document(id.uuidString))
        return .queued {
            try await reportingRejection { finish in
                Task {
                    for await error in answers {
                        finish(error)
                    }
                }
            }
        }
    }

    /// Not awaited: offline the server confirms much later. The stream keeps an
    /// answer that arrives before anyone asks for it.
    private func queue(_ fields: [String: Any], to document: DocumentReference) -> AsyncStream<(any Error)?> {
        let (answers, input) = AsyncStream.makeStream(of: (any Error)?.self)
        document.setData(fields) { error in
            if let error { log(error, operation: "Save") }
            input.yield(error)
            input.finish()
        }
        return answers
    }

    @concurrent
    private nonisolated static func fields(
        for route: TravelRoute,
        id: UUID,
        destination: GeoPoint,
        userID: String
    ) async throws -> sending [String: Any] {
        try RouteHistoryDocument.fields(for: route, id: id, destination: destination, userID: userID)
    }

    func entries(for userID: String, limit: Int) -> AsyncThrowingStream<RouteHistoryPage, any Error> {
        let limit = max(limit, 1)
        let query = paths(of: userID)
            .order(by: "savedAt", descending: true)
            .limit(to: limit + 1)

        return AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            // Holds only the newest snapshot still waiting to be decoded. An
            // error finishes it after that snapshot, not instead of it.
            let (snapshots, input) = AsyncThrowingStream.makeStream(
                of: QuerySnapshot.self,
                bufferingPolicy: .bufferingNewest(1)
            )
            let registration = query.addSnapshotListener { snapshot, error in
                if let error {
                    log(error, operation: "Listening")
                    input.finish(throwing: Self.historyError(error))
                } else if let snapshot {
                    input.yield(snapshot)
                }
            }
            // The only consumer, one snapshot at a time: pages keep their order.
            let decoding = Task {
                do {
                    for try await snapshot in snapshots {
                        let page = await Self.page(of: snapshot, limit: limit)
                        try Task.checkCancellation()
                        continuation.yield(page)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            // Removing a registration is safe from any thread.
            nonisolated(unsafe) let listener = registration
            continuation.onTermination = { _ in
                listener.remove()
                decoding.cancel()
            }
        }
    }

    @concurrent
    private nonisolated static func page(of snapshot: QuerySnapshot, limit: Int) async -> RouteHistoryPage {
        // Cancelled work is thrown away by the caller, so none of it is done.
        guard !Task.isCancelled else { return RouteHistoryPage() }
        let documents = snapshot.documents.map {
            // A pending server timestamp reads as the local time.
            (id: $0.documentID, fields: $0.data(with: .estimate))
        }
        return RouteHistoryDocument.page(of: documents, limit: limit)
    }

    func usage(for userID: String) async throws -> RouteHistoryUsage {
        let database = database
        let count = AggregateField.count()
        let size = AggregateField.sum("sizeInBytes")
        let query = paths(of: userID).aggregate([count, size])
        let result = OSAllocatedUnfairLock(initialState: RouteHistoryUsage())

        do {
            // Aggregations ignore local writes, so those are sent first.
            try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
                database.waitForPendingWrites(completion: finish)
            }
            try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
                query.getAggregation(source: .server) { snapshot, error in
                    if let snapshot {
                        let usage = RouteHistoryUsage(
                            count: (snapshot.get(count) as? NSNumber)?.intValue ?? 0,
                            sizeInBytes: (snapshot.get(size) as? NSNumber)?.int64Value ?? 0
                        )
                        result.withLock { $0 = usage }
                    }
                    finish(error)
                }
            }
        } catch {
            log(error, operation: "Usage")
            throw Self.historyError(error)
        }
        return result.withLock { $0 }
    }

    /// Deletion is permanent, so every doubt removes less. The paths are counted
    /// again after the oldest were read: if another device trimmed in between,
    /// this one does not remove newer paths on top.
    func trim(to limit: Int, keeping id: UUID, for userID: String) async throws {
        guard limit > 0, isSavingEnabled(for: userID), !gate.isBlocked(userID) else { return }
        let generation = gate.generation(of: userID)
        let database = database
        do {
            // Aggregations ignore local writes, so those are sent first.
            try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
                database.waitForPendingWrites(completion: finish)
            }
            let excess = try await serverCount(for: userID) - limit
            guard excess > 0 else { return }
            // A save the server rejected after all must not cost an older path.
            guard try await isOnServer(id, for: userID) else { return }
            let oldest = try await oldestReferences(
                for: userID,
                // One more, in case `id` is among them.
                count: min(excess, Self.trimBatchSize) + 1
            )
            let remaining = try await serverCount(for: userID) - limit
            let count = min(excess, remaining, Self.trimBatchSize)
            guard count > 0 else { return }
            let doomed = Array(oldest.filter { $0.documentID != id.uuidString }.prefix(count))

            // No suspension between this check and the deletion.
            guard isSavingEnabled(for: userID), !gate.isBlocked(userID),
                  gate.generation(of: userID) == generation
            else { return }
            // Unlike a batch, a transaction is never queued while offline.
            try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
                database.runTransaction({ @Sendable transaction, _ in
                    for reference in doomed {
                        transaction.deleteDocument(reference)
                    }
                    return nil
                }, completion: { @Sendable _, error in finish(error) })
            }
        } catch {
            log(error, operation: "Trimming")
            throw Self.historyError(error)
        }
    }

    private func serverCount(for userID: String) async throws -> Int {
        let count = AggregateField.count()
        let query = paths(of: userID).aggregate([count])
        let result = OSAllocatedUnfairLock(initialState: 0)
        try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
            query.getAggregation(source: .server) { snapshot, error in
                let value = (snapshot?.get(count) as? NSNumber)?.intValue ?? 0
                result.withLock { $0 = value }
                finish(error)
            }
        }
        return result.withLock { $0 }
    }

    private func isOnServer(_ id: UUID, for userID: String) async throws -> Bool {
        let document = paths(of: userID).document(id.uuidString)
        let result = OSAllocatedUnfairLock(initialState: false)
        try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
            document.getDocument(source: .server) { snapshot, error in
                let exists = snapshot?.exists ?? false
                result.withLock { $0 = exists }
                finish(error)
            }
        }
        return result.withLock { $0 }
    }

    /// Ordered by one field, so the automatic index is enough.
    private func oldestReferences(for userID: String, count: Int) async throws -> [DocumentReference] {
        let query = paths(of: userID)
            .order(by: "savedAt")
            .limit(to: count)
        let result = OSAllocatedUnfairLock<[DocumentReference]>(initialState: [])
        try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
            query.getDocuments(source: .server) { snapshot, error in
                let references = snapshot?.documents.map(\.reference) ?? []
                result.withLock { $0 = references }
                finish(error)
            }
        }
        return result.withLock { $0 }
    }

    func delete(id: UUID, for userID: String) async throws {
        let document = paths(of: userID).document(id.uuidString)
        try await reportingRejection { finish in
            document.delete { error in
                if let error { log(error, operation: "Deletion") }
                finish(error)
            }
        }
    }

    func deleteAll(for userID: String) async throws {
        gate.beginErasure(of: userID)
        defer { gate.endErasure(of: userID) }
        do {
            try await FirestoreRouteHistoryEraser(database: database).eraseAll(for: userID)
        } catch {
            log(error, operation: "Deletion of all")
            throw Self.historyError(error)
        }
    }

    /// Starts a write and throws if the server rejects it soon enough. Offline
    /// the answer comes much later, so the timeout counts as success.
    private func reportingRejection(
        of start: (@escaping @Sendable ((any Error)?) -> Void) -> Void
    ) async throws {
        do {
            try await BoundedCompletion.wait(timeout: Self.rejectionTimeout, for: start)
        } catch AuthenticationError.network {
            // The write is applied locally and stays queued.
        } catch {
            throw Self.historyError(error)
        }
    }

    private func paths(of userID: String) -> CollectionReference {
        database
            .collection(UserDocument.collection)
            .document(userID)
            .collection(RouteHistoryDocument.subcollection)
    }

    private static func historyError(_ error: any Error) -> RouteHistoryError {
        if let error = error as? RouteHistoryError { return error }
        return AuthenticationError(error) == .network ? .offline : .failed
    }

    /// Domains and codes only: descriptions may contain ids and coordinates.
    private func log(_ error: any Error, operation: String) {
        let error = error as NSError
        logger.error("""
            \(operation, privacy: .public) failed: \
            \(error.domain, privacy: .public) \(error.code, privacy: .public)
            """)
    }
}
