//
//  MapBackgroundView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// The static city map behind onboarding and authentication.
/// Laid out exactly like the image in LaunchScreen.storyboard.
struct MapBackgroundView: View {
    var body: some View {
        GeometryReader { proxy in
            Image(.onboardingMap)
                .resizable()
                .scaledToFill()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
        .background(OnboardingPalette.land)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

#Preview {
    MapBackgroundView()
}
