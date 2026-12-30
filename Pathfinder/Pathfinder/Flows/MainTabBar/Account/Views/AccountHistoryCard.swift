//
//  AccountHistoryCard.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

/// Whether paths are saved, and what the saved ones take up.
struct AccountHistoryCard: View {
    /// `false` for a guest: the card is shown, but inactive.
    let isAvailable: Bool
    @Binding var isSaving: Bool
    let usage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "Path history"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                Toggle(String(localized: "Save path history"), isOn: $isSaving)
                    .accessibilityIdentifier("accountHistoryToggle")
                Divider()
                LabeledContent(String(localized: "Saved data"), value: usage)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(String(localized: "Saved data"))
                    .accessibilityValue(spokenUsage)
                    .accessibilityIdentifier("accountHistoryUsage")
            }
            .disabled(!isAvailable)
            // A disabled toggle alone does not gray out the labels.
            .foregroundStyle(isAvailable ? .primary : .secondary)
            Text(caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
    }

    /// A lone dash is not read out in a useful way.
    private var spokenUsage: String {
        usage == "\u{2014}" ? String(localized: "Not available") : usage
    }

    private var caption: String {
        isAvailable
            ? String(localized: "Paths are saved on this device only.")
            : String(localized: "Sign in to save your path history.")
    }
}

#Preview {
    AccountHistoryCard(isAvailable: true, isSaving: .constant(true), usage: "12 paths · 1.4 MB")
        .padding()
}
