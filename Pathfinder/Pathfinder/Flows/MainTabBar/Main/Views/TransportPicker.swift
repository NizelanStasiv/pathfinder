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
                Text(selection.title)
                Image(systemName: "chevron.down")
                    .font(.footnote.bold())
                    .foregroundStyle(.secondary)
            }
            .font(.headline)
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(.regularMaterial, in: Capsule())
            .contentShape(Capsule())
        }
        .accessibilityLabel(String(localized: "Transport"))
        .accessibilityValue(selection.title)
        .accessibilityIdentifier("transportPicker")
    }
}
