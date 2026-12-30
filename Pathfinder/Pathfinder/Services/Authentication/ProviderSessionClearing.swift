//
//  ProviderSessionClearing.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Ends the identity provider's own session, kept apart from the Firebase one.
protocol ProviderSessionClearing {
    func signOut()

    /// Also withdraws the access the user granted to the app.
    func disconnect() async throws
}
