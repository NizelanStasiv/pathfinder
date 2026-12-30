//
//  AuthenticationError+Message.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated extension AuthenticationError {
    /// `nil` for errors that need no message.
    var message: String? {
        switch self {
        case .cancelled:
            nil
        case .network:
            String(localized: "Check your internet connection and try again.")
        case .notConfigured:
            String(localized: "This sign-in method is not available yet.")
        case .accountExistsWithDifferentProvider:
            String(localized: "An account with this email already exists. Use the other sign-in method.")
        case .accountMismatch:
            String(localized: "Use the account you are signed in with.")
        case .unknown:
            String(localized: "Something went wrong. Please try again.")
        }
    }
}
