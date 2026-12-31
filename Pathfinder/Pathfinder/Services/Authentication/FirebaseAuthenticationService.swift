//
//  FirebaseAuthenticationService.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation
import os

typealias GoogleProviding = CredentialProviding & ReauthenticationCredentialProviding
    & URLHandling & ProviderSessionClearing

final class FirebaseAuthenticationService: AuthenticationServicing {
    private let session: any AuthSessionProviding
    private let google: any GoogleProviding
    private let userStore: any UserStoring
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "Authentication")
    private var isDeletingAccount = false

    init(
        session: any AuthSessionProviding,
        google: any GoogleProviding,
        userStore: any UserStoring
    ) {
        self.session = session
        self.google = google
        self.userStore = userStore
    }

    var currentUser: AuthenticatedUser? {
        session.currentSession?.user
    }

    func signIn(with provider: AuthenticationProvider) async throws -> AuthenticatedUser {
        do {
            guard !isDeletingAccount else { throw AuthenticationError.cancelled }
            let credential = try await google.credential()
            // A deletion may have started while the sheet was open.
            guard !isDeletingAccount else { throw AuthenticationError.cancelled }
            let user = try await session.signIn(with: credential).user
            userStore.saveSignIn(of: user, provider: provider)
            return user
        } catch {
            throw report(error, operation: "Sign-in")
        }
    }

    func signOut() throws {
        // Deletion still needs the session.
        guard !isDeletingAccount else { throw AuthenticationError.cancelled }
        do {
            try session.signOut()
            google.signOut()
        } catch {
            throw report(error, operation: "Sign-out")
        }
    }

    func deleteAccount() async throws {
        guard !isDeletingAccount else { throw AuthenticationError.cancelled }
        guard let current = session.currentSession else { throw AuthenticationError.unknown }
        // Without a linked Google account there is no way to confirm the user.
        guard current.providers.contains(.google) else { throw AuthenticationError.unknown }

        // Also stops `recordActivity()` from recreating the document.
        isDeletingAccount = true
        defer {
            isDeletingAccount = false
            userStore.endDeletion(userID: current.user.id)
        }

        do {
            try await reauthenticateWithGoogle(hint: current.googleEmail ?? current.user.email)
            try await userStore.delete(userID: current.user.id)
            try await session.deleteUser(id: current.user.id)
        } catch {
            throw report(error, operation: "Account deletion")
        }

        endGoogleSession()
    }

    /// Shows the sheet only when the saved session cannot confirm the account.
    private func reauthenticateWithGoogle(hint: String?) async throws {
        if let credential = try await google.silentCredential() {
            do {
                try await session.reauthenticate(with: credential)
                return
            } catch {
                // A retry would reuse the rejected session, so ask again unless
                // the network failed or the request was cancelled.
                let mapped = AuthenticationError(error)
                if mapped == .network || mapped == .cancelled { throw error }
            }
        }
        let credential = try await google.credential(hint: hint)
        try await session.reauthenticate(with: credential)
    }

    /// Not awaited: the account is already gone and the request is unbounded.
    private func endGoogleSession() {
        Task {
            do {
                try await google.disconnect()
            } catch {
                log(error as NSError, operation: "Google disconnect")
            }
            google.signOut()
        }
    }

    private func report(_ error: any Error, operation: String) -> AuthenticationError {
        let mapped = AuthenticationError(error)
        if mapped != .cancelled {
            log(error as NSError, operation: operation)
        }
        return mapped
    }

    /// Domains and codes only: descriptions may contain personal data.
    private func log(_ error: NSError, operation: String) {
        let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
        logger.error("""
            \(operation, privacy: .public) failed: \(error.domain, privacy: .public) \(error.code, privacy: .public), \
            underlying: \(underlying?.domain ?? "none", privacy: .public) \(underlying?.code ?? 0, privacy: .public)
            """)
    }

    func recordActivity() {
        guard !isDeletingAccount, let current = session.currentSession else { return }
        userStore.saveActivity(of: current.user, provider: current.providers.first)
    }

    func handle(_ url: URL) -> Bool {
        google.handle(url)
    }
}
