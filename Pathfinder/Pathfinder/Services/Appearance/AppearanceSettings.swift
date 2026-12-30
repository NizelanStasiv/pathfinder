//
//  AppearanceSettings.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import Observation
import SwiftUI

/// The user's choice between the light and the dark interface.
@Observable
final class AppearanceSettings {
    private static let key = "appearance.isDarkModeEnabled"

    /// `nil` until the user touches the switch: the app then follows the system.
    private(set) var isDarkModeEnabled: Bool?

    private let defaults: UserDefaults?

    var preferredColorScheme: ColorScheme? {
        isDarkModeEnabled.map { $0 ? .dark : .light }
    }

    /// Without `defaults` the choice is kept in memory only, for tests and previews.
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        isDarkModeEnabled = defaults?.object(forKey: Self.key) as? Bool
    }

    func setDarkMode(_ isEnabled: Bool) {
        isDarkModeEnabled = isEnabled
        defaults?.set(isEnabled, forKey: Self.key)
    }
}
