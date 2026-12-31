//
//  ProviderCredential.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

/// Tokens returned by an identity provider, independent of Firebase types.
nonisolated enum ProviderCredential: Equatable, Sendable {
    case google(idToken: String, accessToken: String)
}
