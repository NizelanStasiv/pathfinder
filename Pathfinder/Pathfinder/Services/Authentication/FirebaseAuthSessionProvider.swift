//
//  FirebaseAuthSessionProvider.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import FirebaseAuth
import Foundation

struct FirebaseAuthSessionProvider: AuthSessionProviding {
    private let auth: Auth

    init(auth: Auth = Auth.auth()) {
        self.auth = auth
    }

    var currentSession: AuthSession? {
        auth.currentUser.map { session(for: $0) }
    }

    func signIn(with credential: ProviderCredential) async throws -> AuthSession {
        let user = try await auth.signIn(with: firebaseCredential(for: credential)).user
        return session(for: user)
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
        }
    }

    private func session(for user: User) -> AuthSession {
        let providers = user.providerData.compactMap { info -> AuthenticationProvider? in
            switch info.providerID {
            case "google.com": .google
            default: nil
            }
        }
        return AuthSession(
            user: AuthenticatedUser(
                id: user.uid,
                displayName: user.displayName.flatMap { $0.isEmpty ? nil : $0 },
                email: user.email,
                photoURL: user.photoURL,
                createdAt: user.metadata.creationDate
            ),
            providers: providers,
            googleEmail: user.providerData.first { $0.providerID == "google.com" }?.email
        )
    }
}
