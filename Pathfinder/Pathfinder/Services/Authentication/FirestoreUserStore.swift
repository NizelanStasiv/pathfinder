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
    private static let deletionTimeout = Duration.seconds(10)

    init(database: Firestore = Firestore.firestore()) {
        self.database = database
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

        // A save still queued from earlier must not recreate the document.
        try await BoundedCompletion.wait(timeout: Self.deletionTimeout) { finish in
            database.waitForPendingWrites(completion: finish)
        }
        // Unlike a plain delete, a transaction is never queued while offline.
        try await BoundedCompletion.wait(timeout: Self.deletionTimeout) { finish in
            database.runTransaction({ @Sendable transaction, _ in
                transaction.deleteDocument(document)
                return nil
            }, completion: { _, error in finish(error) })
        }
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
