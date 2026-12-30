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
    private let apple: any CredentialProviding
    private let userStore: any UserStoring
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "Authentication")
    private var isDeletingAccount = false

    init(
        session: any AuthSessionProviding,
        google: any GoogleProviding,
        apple: any CredentialProviding,
        userStore: any UserStoring
    ) {
        self.session = session
        self.google = google
        self.apple = apple
        self.userStore = userStore
    }

    var currentUser: AuthenticatedUser? {
        session.currentSession?.user
    }

    func signIn(with provider: AuthenticationProvider) async throws -> AuthenticatedUser {
        do {
            guard !isDeletingAccount else { throw AuthenticationError.cancelled }
            let credential = try await credential(from: provider)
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
        // Apple comes first because its token can only be revoked with a fresh code.
        guard let provider = [AuthenticationProvider.apple, .google].first(where: current.providers.contains)
        else { throw AuthenticationError.unknown }

        // Also stops `recordActivity()` from recreating the document.
        isDeletingAccount = true
        defer { isDeletingAccount = false }

        do {
            var appleCredential: ProviderCredential?
            if provider == .apple {
                // The system sheet cannot switch accounts and yields the code to revoke.
                let credential = try await apple.credential()
                try await session.reauthenticate(with: credential)
                appleCredential = credential
            } else {
                try await reauthenticateWithGoogle(hint: current.googleEmail ?? current.user.email)
            }
            try await userStore.delete(userID: current.user.id)
            if case let .apple(_, _, _, authorizationCode) = appleCredential {
                await revokeAppleToken(authorizationCode)
            }
            try await session.deleteUser(id: current.user.id)
        } catch {
            throw report(error, operation: "Account deletion")
        }

        endGoogleSession(isLinked: current.providers.contains(.google))
    }

    private func credential(from provider: AuthenticationProvider) async throws -> ProviderCredential {
        switch provider {
        case .google: try await google.credential()
        case .apple: try await apple.credential()
        }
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

    /// A failure does not stop the deletion: the stored data is already gone,
    /// and a revocation setup problem must not keep the user from leaving.
    private func revokeAppleToken(_ authorizationCode: String?) async {
        guard let authorizationCode else {
            logger.error("Apple token not revoked: no authorization code")
            return
        }
        do {
            try await session.revokeAppleToken(authorizationCode: authorizationCode)
        } catch {
            log(error as NSError, operation: "Apple token revocation")
        }
    }

    /// Not awaited: the account is already gone and the request is unbounded.
    private func endGoogleSession(isLinked: Bool) {
        guard isLinked else {
            google.signOut()
            return
        }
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
        // With several linked providers the last used one is unknown here,
        // so the stored value is left untouched.
        let provider = current.providers.count == 1 ? current.providers.first : nil
        userStore.saveActivity(of: current.user, provider: provider)
    }

    func handle(_ url: URL) -> Bool {
        google.handle(url)
    }
}
