//
//  UserStoring.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Saves are fire-and-forget: offline they finish only after reconnecting.
protocol UserStoring {
    func saveSignIn(of user: AuthenticatedUser, provider: AuthenticationProvider)
    func saveActivity(of user: AuthenticatedUser, provider: AuthenticationProvider?)

    /// Removes the user's document and saved paths. Returns only after the
    /// server confirmed the removal. Saving paths stays blocked afterwards.
    func delete(userID: String) async throws
    /// Call when the account deletion has finished or failed.
    func endDeletion(userID: String)
}

extension UserStoring {
    func endDeletion(userID: String) {}
}
