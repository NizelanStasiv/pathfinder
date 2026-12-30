//
//  ReauthenticationCredentialProviding.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Credentials for confirming the account that is already signed in.
protocol ReauthenticationCredentialProviding {
    /// Uses the saved session and shows no UI. Returns `nil` when there is no
    /// usable one. Throws `AuthenticationError.network` when it cannot be checked.
    func silentCredential() async throws -> ProviderCredential?

    /// Shows the sign-in sheet with the account for `hint` preselected.
    func credential(hint: String?) async throws -> ProviderCredential
}
