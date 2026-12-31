//
//  MapTokenNoticeView.swift
//  Pathfinder
//
//  Created by MacZone on 31.12.2026.
//

import SwiftUI

/// Explains why there is no map and offers to try again.
struct MapTokenNoticeView: View {
    let error: MapboxTokenError
    let onRetry: () -> Void

    static func message(for error: MapboxTokenError) -> String {
        switch error {
        case .network:
            String(localized: "The map couldn't load. Check your internet connection.")
        case .notConfigured, .cancelled:
            String(localized: "The map is not available right now. Please try again later.")
        }
    }

    private var systemImage: String {
        error == .network ? "wifi.exclamationmark" : "exclamationmark.triangle"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(Self.message(for: error), systemImage: systemImage)
                .font(.subheadline)
            Button(String(localized: "Retry"), action: onRetry)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("retryMapButton")
        }
        .overlayCard()
    }
}
