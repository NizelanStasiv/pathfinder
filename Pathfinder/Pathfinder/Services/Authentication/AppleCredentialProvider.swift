//
//  AppleCredentialProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import AuthenticationServices

final class AppleCredentialProvider: CredentialProviding {
    /// Retains the controller and its delegate while the sheet is on screen.
    private var authorization: AppleAuthorization?

    func credential() async throws -> ProviderCredential {
        // A second request while the sheet is open is dropped silently.
        guard authorization == nil else { throw AuthenticationError.cancelled }
        guard let window = ActiveWindow.current else { throw AuthenticationError.unknown }

        let authorization = AppleAuthorization(anchor: window)
        self.authorization = authorization
        defer { self.authorization = nil }

        return try await authorization.perform()
    }
}
