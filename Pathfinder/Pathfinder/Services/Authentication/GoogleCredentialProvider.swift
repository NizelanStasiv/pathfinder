//
//  GoogleCredentialProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation
import GoogleSignIn
import os

final class GoogleCredentialProvider: CredentialProviding, ReauthenticationCredentialProviding, URLHandling,
    ProviderSessionClearing {
    private let clientID: String?
    private let bundle: Bundle
    /// GIDSignIn keeps one pending request, so overlapping calls are dropped.
    private var isSigningIn = false
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "Authentication")
    private static let silentTimeout = Duration.seconds(10)

    init(clientID: String?, bundle: Bundle = .main) {
        self.clientID = clientID
        self.bundle = bundle
    }

    func credential() async throws -> ProviderCredential {
        try await credential(hint: nil)
    }

    func silentCredential() async throws -> ProviderCredential? {
        guard !isSigningIn else { throw AuthenticationError.cancelled }
        isSigningIn = true
        defer { isSigningIn = false }

        let signIn = GIDSignIn.sharedInstance
        if let clientID {
            signIn.configuration = GIDConfiguration(clientID: clientID)
        }

        do {
            if signIn.currentUser == nil {
                guard signIn.hasPreviousSignIn() else { return nil }
                try await BoundedCompletion.wait(timeout: Self.silentTimeout) { finish in
                    signIn.restorePreviousSignIn { @Sendable _, error in finish(error) }
                }
            }
            guard let user = signIn.currentUser else { return nil }
            // Also renews an ID token that expired or is about to.
            try await BoundedCompletion.wait(timeout: Self.silentTimeout) { finish in
                user.refreshTokensIfNeeded { @Sendable _, error in finish(error) }
            }
            guard let idToken = user.idToken,
                  let expiration = idToken.expirationDate,
                  expiration > Date()
            else { return nil }

            return .google(idToken: idToken.tokenString, accessToken: user.accessToken.tokenString)
        } catch {
            guard AuthenticationError(error) != .network else { throw AuthenticationError.network }
            // A revoked or expired session: the sheet can replace it.
            let error = error as NSError
            logger.notice("Saved Google session unusable: \(error.domain, privacy: .public) \(error.code)")
            return nil
        }
    }

    func credential(hint: String?) async throws -> ProviderCredential {
        guard let clientID,
              GoogleURLScheme.isRegistered(clientID: clientID, infoDictionary: bundle.infoDictionary)
        else {
            throw AuthenticationError.notConfigured
        }
        guard !isSigningIn else { throw AuthenticationError.cancelled }
        guard let presenter = ActiveWindow.topViewController else {
            throw AuthenticationError.unknown
        }

        isSigningIn = true
        defer { isSigningIn = false }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        let user = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter, hint: hint).user

        guard let idToken = user.idToken?.tokenString else {
            throw AuthenticationError.unknown
        }
        return .google(idToken: idToken, accessToken: user.accessToken.tokenString)
    }

    func handle(_ url: URL) -> Bool {
        GIDSignIn.sharedInstance.handle(url)
    }

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
    }

    func disconnect() async throws {
        try await GIDSignIn.sharedInstance.disconnect()
    }
}
