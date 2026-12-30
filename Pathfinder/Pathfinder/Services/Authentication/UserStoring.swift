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

    /// Returns only after the server confirmed the removal.
    func delete(userID: String) async throws
}
