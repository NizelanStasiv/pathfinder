//
//  FirestorePremiumStore.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import FirebaseFirestore
import Foundation
import os

/// `PremiumStoring` in the `premium` field of `users/{uid}`.
struct FirestorePremiumStore: PremiumStoring {
    private let database: Firestore
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "PremiumStore")
    private static let timeout = Duration.seconds(10)

    init(database: Firestore = Firestore.firestore()) {
        self.database = database
    }

    func premiumPlan(for userID: String) async throws -> PremiumPlan? {
        let document = database.collection(UserDocument.collection).document(userID)
        let plan = OSAllocatedUnfairLock<PremiumPlan?>(initialState: nil)

        try await logged("Read") {
            try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
                // The cache could miss a plan bought on another device.
                document.getDocument(source: .server) { @Sendable snapshot, error in
                    do {
                        if let error { throw error }
                        let stored = try UserDocument.premiumPlan(from: snapshot?.data())
                        plan.withLock { $0 = stored }
                        finish(nil)
                    } catch {
                        finish(error)
                    }
                }
            }
        }
        return plan.withLock { $0 }
    }

    /// A stored plan this version does not know is left in place.
    /// After a timeout the started transaction may still reach the server.
    func setPremiumPlan(_ plan: PremiumPlan, for userID: String) async throws {
        try await transaction("Write", for: userID) { transaction, document, _ in
            transaction.setData(UserDocument.premiumFields(for: plan), forDocument: document, merge: true)
        }
    }

    /// Deletes only the plan field. Without one nothing is written, so no
    /// document is created. Otherwise as `setPremiumPlan(_:for:)`.
    func removePremiumPlan(for userID: String) async throws {
        try await transaction("Removal", for: userID) { transaction, document, stored in
            guard stored != nil else { return }
            transaction.updateData(UserDocument.premiumRemovalFields(), forDocument: document)
        }
    }

    /// Reads the stored plan and lets `write` change the document. An unknown
    /// plan aborts before `write`.
    private func transaction(
        _ operation: String,
        for userID: String,
        write: @escaping @Sendable (Transaction, DocumentReference, PremiumPlan?) -> Void
    ) async throws {
        let database = database
        let document = database.collection(UserDocument.collection).document(userID)
        // Kept here because Firestore hands back errors as `NSError`.
        let isUnrecognized = OSAllocatedUnfairLock(initialState: false)

        try await logged(operation) {
            do {
                // Unlike a plain write, a transaction is never queued while offline.
                try await BoundedCompletion.wait(timeout: Self.timeout) { finish in
                    database.runTransaction({ @Sendable transaction, errorPointer in
                        // The block runs again on a retry.
                        isUnrecognized.withLock { $0 = false }
                        do {
                            let snapshot = try transaction.getDocument(document)
                            let stored = try UserDocument.premiumPlan(from: snapshot.data())
                            write(transaction, document, stored)
                        } catch {
                            if case PremiumError.unrecognizedPlan = error {
                                isUnrecognized.withLock { $0 = true }
                            }
                            // Aborts the transaction. Read errors keep their domain and code.
                            errorPointer?.pointee = error as NSError
                        }
                        return nil
                    }, completion: { @Sendable _, error in finish(error) })
                }
            } catch {
                if isUnrecognized.withLock({ $0 }) {
                    throw PremiumError.unrecognizedPlan
                }
                throw error
            }
        }
    }

    /// Domains and codes only: descriptions may contain the user id.
    private func logged(_ operation: String, _ work: () async throws -> Void) async throws {
        do {
            try await work()
        } catch {
            let code = error as NSError
            logger.error("""
                \(operation, privacy: .public) failed: \
                \(code.domain, privacy: .public) \(code.code, privacy: .public)
                """)
            throw error
        }
    }
}
