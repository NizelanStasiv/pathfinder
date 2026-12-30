//
//  AuthenticationButtonLabel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// Icon and title of a sign-in button. The spinner takes the place of the
/// icon, so the button keeps its size.
struct AuthenticationButtonLabel: View {
    @ScaledMetric(relativeTo: .headline) private var iconSize: CGFloat = 20

    let title: String
    let icon: Image
    let isLoading: Bool
    let spinnerColor: Color

    var body: some View {
        HStack(spacing: 10) {
            icon
                .resizable()
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)
                .opacity(isLoading ? 0 : 1)
                .accessibilityHidden(true)
                .overlay {
                    if isLoading {
                        ProgressView()
                            .tint(spinnerColor)
                    }
                }
            Text(title)
        }
    }
}
