//
//  RouteHistoryPreferences.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Foundation

/// Choices about the history list that stay on this device.
final class RouteHistoryPreferences {
    private static let skipsKey = "routeHistory.skipsDeleteConfirmation"

    /// Set by "Don't ask again" when one path is deleted.
    var skipsDeleteConfirmation: Bool {
        didSet { defaults?.set(skipsDeleteConfirmation, forKey: Self.skipsKey) }
    }

    private let defaults: UserDefaults?

    /// Without `defaults` the choice is kept in memory only, for tests and previews.
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        skipsDeleteConfirmation = defaults?.bool(forKey: Self.skipsKey) ?? false
    }
}
