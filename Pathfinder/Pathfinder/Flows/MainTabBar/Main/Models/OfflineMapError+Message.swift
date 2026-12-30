//
//  OfflineMapError+Message.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation

nonisolated extension OfflineMapError {
    /// For a failed deletion. `nil` for errors that need no message.
    var deletionMessage: String? {
        self == .cancelled ? nil : String(localized: "This offline map couldn't be deleted. Try again.")
    }

    /// For a list that could not be read. `nil` for errors that need no message.
    var listMessage: String? {
        self == .cancelled ? nil : String(localized: "Your offline maps couldn't be loaded. Try again.")
    }

    /// For a download. `nil` for errors that need no message.
    var message: String? {
        switch self {
        case .cancelled:
            nil
        case .invalidBounds:
            String(localized: "This area can't be downloaded. Move the map and try again.")
        case .regionTooLarge:
            String(localized: "This area is too large. Zoom in and try again.")
        case .tileLimitExceeded:
            String(localized: "The offline map limit is reached. Delete a downloaded area and try again.")
        case .downloadInProgress:
            String(localized: "Another download is running. Wait for it to finish.")
        case .network:
            String(localized: "The download failed. Check your internet connection and try again.")
        case .storage:
            String(localized: "There is not enough storage. Free up space and try again.")
        case .unknown:
            String(localized: "Something went wrong. Check your internet connection and try again.")
        }
    }
}
