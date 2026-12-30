//
//  TransitAttributionLink.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// Transitous requires this wherever its routes are shown. It sits outside the
/// scrolling panel, so that it is always on screen.
struct TransitAttributionLink: View {
    var body: some View {
        if let url = TransitousAttribution.sourcesURL {
            Link(destination: url) {
                Text(String(localized: "Transit data: Transitous"))
                    .font(.footnote)
                    .underline()
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            // Keeps room for the panel in landscape.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityIdentifier("transitAttributionLink")
        }
    }
}
