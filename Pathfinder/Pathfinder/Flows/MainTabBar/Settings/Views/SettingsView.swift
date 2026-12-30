//
//  SettingsView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct SettingsView: View {
    @State private var viewModel: SettingsViewModel
    @Environment(\.colorScheme) private var colorScheme

    init(viewModel: SettingsViewModel = SettingsViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                darkModeCard
                    // Keeps the content from stretching across an iPad.
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(.systemGroupedBackground))
            // The container makes the identifier discoverable and keeps
            // any child elements visible to VoiceOver and UI tests.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settingsScreen")
            .navigationTitle(viewModel.title)
            // The title takes the bar row, without an empty row above it.
            .toolbarTitleDisplayMode(.inlineLarge)
        }
    }

    private var darkModeCard: some View {
        Toggle(String(localized: "Dark mode"), isOn: isDarkMode)
            .accessibilityIdentifier("settingsDarkModeToggle")
            .padding(24)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
    }

    private var isDarkMode: Binding<Bool> {
        Binding(
            get: { viewModel.isDarkMode(current: colorScheme) },
            set: { viewModel.setDarkMode($0) }
        )
    }
}

#Preview {
    SettingsView()
}
