//
//  AuthSessionProviding.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

protocol AuthSessionProviding {
    var currentSession: AuthSession? { get }

    func signIn(with credential: ProviderCredential) async throws -> AuthSession
    /// Fails when the credential belongs to another account.
    func reauthenticate(with credential: ProviderCredential) async throws
    func revokeAppleToken(authorizationCode: String) async throws
    /// Fails unless the signed-in user has this id.
    func deleteUser(id: String) async throws
    func signOut() throws
}
