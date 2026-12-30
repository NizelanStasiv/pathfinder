//
//  ProviderCredential.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

/// Tokens returned by an identity provider, independent of Firebase types.
nonisolated enum ProviderCredential: Equatable, Sendable {
    case google(idToken: String, accessToken: String)
    /// The authorization code is single use and needed to revoke Apple's token.
    case apple(
        idToken: String,
        rawNonce: String,
        fullName: PersonNameComponents?,
        authorizationCode: String? = nil
    )
}
