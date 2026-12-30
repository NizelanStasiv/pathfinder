//
//  FirebaseAuthSessionProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import FirebaseAuth
import Foundation
import os

struct FirebaseAuthSessionProvider: AuthSessionProviding {
    private let auth: Auth
    private let logger = Logger(subsystem: "Pet.Pathfinder.Pathfinder", category: "Authentication")

    init(auth: Auth = Auth.auth()) {
        self.auth = auth
    }

    var currentSession: AuthSession? {
        auth.currentUser.map { session(for: $0, fallbackName: nil) }
    }

    func signIn(with credential: ProviderCredential) async throws -> AuthSession {
        var appleName: String?
        if case let .apple(_, _, fullName, _) = credential {
            appleName = fullName.flatMap(Self.displayName(from:))
        }

        let user = try await auth.signIn(with: firebaseCredential(for: credential)).user
        if let appleName, user.displayName?.isEmpty != false {
            // Not awaited: sign-in has already succeeded.
            Task { await saveDisplayName(appleName, for: user) }
        }
        return session(for: user, fallbackName: appleName)
    }

    func reauthenticate(with credential: ProviderCredential) async throws {
        let user = try signedInUser()
        let expectedID = user.uid
        let authCredential = firebaseCredential(for: credential)

        // Not the async variant: for another account the SDK passes a result
        // together with `userMismatch`, and that wrapper reads the result first.
        let reauthenticatedID: String? = try await withCheckedThrowingContinuation { continuation in
            user.reauthenticate(with: authCredential) { @Sendable result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: result?.user.uid)
                }
            }
        }
        guard reauthenticatedID == expectedID else { throw AuthenticationError.accountMismatch }
    }

    func revokeAppleToken(authorizationCode: String) async throws {
        // The SDK never completes this call when nobody is signed in.
        _ = try signedInUser()
        try await auth.revokeToken(withAuthorizationCode: authorizationCode)
    }

    func deleteUser(id: String) async throws {
        guard let user = auth.currentUser, user.uid == id else {
            throw AuthenticationError.accountMismatch
        }
        try await user.delete()
    }

    func signOut() throws {
        try auth.signOut()
    }

    private func signedInUser() throws -> User {
        guard let user = auth.currentUser else { throw AuthenticationError.unknown }
        return user
    }

    private func firebaseCredential(for credential: ProviderCredential) -> AuthCredential {
        switch credential {
        case let .google(idToken, accessToken):
            GoogleAuthProvider.credential(withIDToken: idToken, accessToken: accessToken)
        case let .apple(idToken, rawNonce, fullName, _):
            OAuthProvider.appleCredential(
                withIDToken: idToken,
                rawNonce: rawNonce,
                fullName: fullName
            )
        }
    }

    /// Apple sends the name only once, so it is kept on the account as well.
    private func saveDisplayName(_ name: String, for user: User) async {
        let request = user.createProfileChangeRequest()
        request.displayName = name
        do {
            try await request.commitChanges()
        } catch {
            let error = error as NSError
            logger.error("Profile update failed: \(error.domain, privacy: .public) \(error.code)")
        }
    }

    private func session(for user: User, fallbackName: String?) -> AuthSession {
        let providers = user.providerData.compactMap { info -> AuthenticationProvider? in
            switch info.providerID {
            case "google.com": .google
            case "apple.com": .apple
            default: nil
            }
        }
        return AuthSession(
            user: AuthenticatedUser(
                id: user.uid,
                displayName: user.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName,
                email: user.email,
                photoURL: user.photoURL,
                createdAt: user.metadata.creationDate
            ),
            providers: providers,
            googleEmail: user.providerData.first { $0.providerID == "google.com" }?.email
        )
    }

    private static func displayName(from components: PersonNameComponents) -> String? {
        let name = PersonNameComponentsFormatter().string(from: components)
        return name.isEmpty ? nil : name
    }
}
