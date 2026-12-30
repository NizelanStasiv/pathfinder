//
//  UserDocument.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import FirebaseFirestore
import Foundation

/// Fields of `users/{uid}`. Keep in sync with `firestore.rules`.
/// Missing values are omitted so that a merge never erases stored ones.
nonisolated enum UserDocument {
    static let collection = "users"

    static func signInFields(
        for user: AuthenticatedUser,
        provider: AuthenticationProvider
    ) -> [String: Any] {
        var fields = activityFields(for: user, provider: provider)
        fields["displayName"] = user.displayName
        fields["email"] = user.email
        fields["photoURL"] = user.photoURL?.absoluteString
        return fields
    }

    static func activityFields(
        for user: AuthenticatedUser,
        provider: AuthenticationProvider?
    ) -> [String: Any] {
        var fields: [String: Any] = ["lastActiveAt": FieldValue.serverTimestamp()]
        fields["provider"] = provider?.rawValue
        fields["createdAt"] = user.createdAt.map(Timestamp.init(date:))
        return fields
    }
}
