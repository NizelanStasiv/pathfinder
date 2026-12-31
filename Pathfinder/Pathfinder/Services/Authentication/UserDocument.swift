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
    /// Text: a `PremiumPlan` raw value. Absent without a plan.
    static let premiumField = "premium"
    /// The rules require it on every write.
    static let lastActiveAtField = "lastActiveAt"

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
        var fields: [String: Any] = [lastActiveAtField: FieldValue.serverTimestamp()]
        fields["provider"] = provider?.rawValue
        fields["createdAt"] = user.createdAt.map(Timestamp.init(date:))
        return fields
    }

    static func premiumFields(for plan: PremiumPlan) -> [String: Any] {
        [premiumField: plan.rawValue, lastActiveAtField: FieldValue.serverTimestamp()]
    }

    /// For an update of an existing document: deletes the plan, nothing else.
    static func premiumRemovalFields() -> [String: Any] {
        [premiumField: FieldValue.delete(), lastActiveAtField: FieldValue.serverTimestamp()]
    }

    /// `nil` without the field. Any other value than a known plan throws, so
    /// that it is not taken for "no plan".
    static func premiumPlan(from data: [String: Any]?) throws -> PremiumPlan? {
        guard let value = data?[premiumField] else { return nil }
        guard let plan = (value as? String).flatMap(PremiumPlan.init(rawValue:)) else {
            throw PremiumError.unrecognizedPlan
        }
        return plan
    }
}
