//
//  AuthenticationNonce.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import CryptoKit
import Foundation

/// Binds an Apple identity token to a single sign-in request.
nonisolated enum AuthenticationNonce {
    static func random() -> String {
        // SystemRandomNumberGenerator is cryptographically secure.
        var generator = SystemRandomNumberGenerator()
        return (0..<32)
            .map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &generator)) }
            .joined()
    }

    static func sha256(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
