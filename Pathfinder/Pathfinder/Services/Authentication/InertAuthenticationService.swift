//
//  InertAuthenticationService.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// Stands in where Firebase is not configured: unit test host and previews.
struct InertAuthenticationService: AuthenticationServicing {
    var currentUser: AuthenticatedUser? { nil }

    func signIn(with provider: AuthenticationProvider) async throws -> AuthenticatedUser {
        throw AuthenticationError.notConfigured
    }

    func signOut() throws {}

    func deleteAccount() async throws {
        throw AuthenticationError.notConfigured
    }

    func recordActivity() {}

    func handle(_ url: URL) -> Bool { false }
}
