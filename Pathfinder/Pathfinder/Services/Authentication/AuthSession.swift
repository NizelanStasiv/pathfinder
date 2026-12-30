//
//  AuthSession.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

nonisolated struct AuthSession: Equatable, Sendable {
    let user: AuthenticatedUser
    /// Providers linked to the account.
    let providers: [AuthenticationProvider]
    /// Email of the linked Google account.
    var googleEmail: String? = nil
}
