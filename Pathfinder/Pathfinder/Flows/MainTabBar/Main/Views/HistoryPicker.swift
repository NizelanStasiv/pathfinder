//
//  HistoryPicker.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

/// Opens the history dropdown. Looks like `TransportPicker`.
struct HistoryPicker: View {
    let availability: RouteHistoryViewModel.Availability
    let isExpanded: Bool
    /// Leaves out the title where there is no room for it.
    var isCompact = false
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                if !isCompact {
                    Text(String(localized: "History"))
                }
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.footnote.bold())
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(availability == .available ? .primary : .secondary)
            .mapCapsule()
        }
        .buttonStyle(.plain)
        .disabled(availability != .available)
        .accessibilityLabel(String(localized: "Path history"))
        .accessibilityValue(value)
        .accessibilityIdentifier("historyPicker")
    }

    private var value: String {
        switch availability {
        case .guest:
            String(localized: "Unavailable. Sign in to see your history.")
        case .empty:
            String(localized: "No saved paths yet")
        case .available:
            isExpanded ? String(localized: "Expanded") : String(localized: "Collapsed")
        }
    }
}
