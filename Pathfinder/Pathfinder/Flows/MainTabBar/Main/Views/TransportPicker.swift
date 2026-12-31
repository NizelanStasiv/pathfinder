//
//  TransportPicker.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct TransportPicker: View {
    let selection: TravelMode
    let onSelect: (TravelMode) -> Void
    /// Leaves out the title where there is no room for it.
    var isCompact = false

    var body: some View {
        Menu {
            Picker(String(localized: "Transport"), selection: Binding(get: { selection }, set: onSelect)) {
                ForEach(TravelMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.systemImage)
                        .tag(mode)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: selection.systemImage)
                if !isCompact {
                    Text(selection.title)
                }
                Image(systemName: "chevron.down")
                    .font(.footnote.bold())
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .mapCapsule()
        }
        .accessibilityLabel(String(localized: "Transport"))
        .accessibilityValue(selection.title)
        .accessibilityIdentifier("transportPicker")
    }
}
