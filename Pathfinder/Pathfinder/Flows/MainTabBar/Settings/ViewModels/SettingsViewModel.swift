//
//  SettingsViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation
import Observation
import SwiftUI

@Observable
final class SettingsViewModel {
    private(set) var model: SettingsModel

    private let appearance: AppearanceSettings

    var title: String {
        model.title
    }

    init(
        model: SettingsModel = SettingsModel(title: String(localized: "Settings")),
        appearance: AppearanceSettings = AppearanceSettings()
    ) {
        self.model = model
        self.appearance = appearance
    }

    /// Until the user chooses, the switch shows what the system uses.
    func isDarkMode(current scheme: ColorScheme) -> Bool {
        appearance.isDarkModeEnabled ?? (scheme == .dark)
    }

    func setDarkMode(_ isEnabled: Bool) {
        appearance.setDarkMode(isEnabled)
    }
}
