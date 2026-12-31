//
//  AuthenticationButtonLabel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// Logo and title of the Google sign-in button. The spinner takes the place
/// of the logo, so the button keeps its size.
struct AuthenticationButtonLabel: View {
    @ScaledMetric(relativeTo: .headline) private var iconSize: CGFloat = 20

    let isLoading: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(.googleLogo)
                .resizable()
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)
                .opacity(isLoading ? 0 : 1)
                .accessibilityHidden(true)
                .overlay {
                    if isLoading {
                        ProgressView()
                            .tint(Color(.brandDark))
                    }
                }
            Text(String(localized: "Continue with Google"))
        }
    }
}
