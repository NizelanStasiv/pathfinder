//
//  FirestoreRouteHistoryEraser.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import FirebaseFirestore
import os

/// Holds saves back while paths are being removed, so that none is recreated.
final class RouteHistoryWriteGate {
    static let shared = RouteHistoryWriteGate()

    private var erasures: [String: Int] = [:]
    private var deletedAccounts: Set<String> = []
    private var generations: [String: Int] = [:]

    /// Changes whenever a removal begins, so that work started before it can
    /// be dropped even if the removal has already ended.
    func generation(of userID: String) -> Int {
        generations[userID, default: 0]
    }

    func isBlocked(_ userID: String) -> Bool {
        erasures[userID] != nil || deletedAccounts.contains(userID)
    }

    func beginErasure(of userID: String) {
        generations[userID, default: 0] += 1
        erasures[userID, default: 0] += 1
    }

    func endErasure(of userID: String) {
        let remaining = (erasures[userID] ?? 0) - 1
        erasures[userID] = remaining > 0 ? remaining : nil
    }

    /// Lasts until the whole account deletion has finished or failed.
    func beginAccountDeletion(of userID: String) {
        generations[userID, default: 0] += 1
        deletedAccounts.insert(userID)
    }

    func endAccountDeletion(of userID: String) {
        deletedAccounts.remove(userID)
    }
}

/// Removes every path of a user, shared by "delete all" and account deletion.
struct FirestoreRouteHistoryEraser {
    private static let timeout = Duration.seconds(10)
    private static let deadline = Duration.seconds(120)
    /// Whole documents are downloaded, so kept well below the batch limit of 500.
    private static let batchSize = 100

    let database: Firestore

    /// Returns only after the server holds no more paths. Block saves first.
    func eraseAll(for userID: String) async throws {
        let database = database
        // Also sends writes that are still queued, so the server query sees them.
        try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
            database.waitForPendingWrites(completion: finish)
        }

        let end = ContinuousClock.now + Self.deadline
        while true {
            let references = try await serverReferences(for: userID)
            if references.isEmpty { return }
            // What is left is removed by the next attempt.
            guard ContinuousClock.now < end else { throw RouteHistoryError.failed }

            // Unlike a transaction, a batch also updates the local cache.
            let batch = database.batch()
            for reference in references {
                batch.deleteDocument(reference)
            }
            try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
                batch.commit(completion: finish)
            }
        }
    }

    /// Never answered from the cache, so it fails while offline.
    private func serverReferences(for userID: String) async throws -> [DocumentReference] {
        let query = database
            .collection(UserDocument.collection)
            .document(userID)
            .collection(RouteHistoryDocument.subcollection)
            .limit(to: Self.batchSize)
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
}
