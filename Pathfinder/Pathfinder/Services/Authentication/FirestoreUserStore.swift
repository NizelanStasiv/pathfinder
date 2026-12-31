//
//  FirestoreUserStore.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import FirebaseFirestore
import os

struct FirestoreUserStore: UserStoring {
    private let database: Firestore
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "UserStore")
    private let gate: RouteHistoryWriteGate
    private static let deletionTimeout = Duration.seconds(10)

    init(database: Firestore = Firestore.firestore(), gate: RouteHistoryWriteGate = .shared) {
        self.database = database
        self.gate = gate
    }

    func saveSignIn(of user: AuthenticatedUser, provider: AuthenticationProvider) {
        merge(UserDocument.signInFields(for: user, provider: provider), userID: user.id)
    }

    func saveActivity(of user: AuthenticatedUser, provider: AuthenticationProvider?) {
        merge(UserDocument.activityFields(for: user, provider: provider), userID: user.id)
    }

    func delete(userID: String) async throws {
        let database = database
        let document = database.collection(UserDocument.collection).document(userID)

        // Subcollections outlive their document, so the paths go first. This
        // also waits for queued saves, which must not recreate the document.
        gate.beginAccountDeletion(of: userID)
        do {
            try await FirestoreRouteHistoryEraser(database: database).eraseAll(for: userID)
        } catch {
            let error = error as NSError
            logger.error("Path removal failed: \(error.domain, privacy: .public) \(error.code)")
            throw error
        }
        // Unlike a plain delete, a transaction is never queued while offline.
        try await BoundedCompletion.wait(timeout: Self.deletionTimeout) { finish in
            database.runTransaction({ @Sendable transaction, _ in
                transaction.deleteDocument(document)
                return nil
            }, completion: { _, error in finish(error) })
        }
    }

    func endDeletion(userID: String) {
        gate.endAccountDeletion(of: userID)
    }

    private func merge(_ fields: [String: Any], userID: String) {
        database
            .collection(UserDocument.collection)
            .document(userID)
            .setData(fields, merge: true) { [logger] error in
                guard let error = error as NSError? else { return }
                logger.error("User write failed: \(error.domain, privacy: .public) \(error.code)")
            }
    }
}
