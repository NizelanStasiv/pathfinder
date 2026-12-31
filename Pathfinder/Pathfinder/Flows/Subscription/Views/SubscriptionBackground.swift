//
//  SubscriptionBackground.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

/// Blurred gradient circles in the brand colors, partly off screen. Use it as a
/// background, so that it takes no part in the layout.
struct SubscriptionBackground: View {
    private struct Bubble {
        /// Center as a fraction of the size.
        let center: UnitPoint
        /// Diameter as a fraction of the shorter side.
        let scale: CGFloat
        /// Multiplies the opacity of both gradient stops.
        let strength: Double
        /// Where the gradient begins, at the light color.
        let start: UnitPoint
        /// Where the gradient ends, at the dark color.
        let end: UnitPoint
    }

    /// The dark stop is more opaque, so that it stays green and does not turn
    /// grey over the background.
    private static let lightOpacity = 0.48
    private static let darkOpacity = 0.6
    /// Blur radius as a fraction of the shorter side.
    private static let blurScale: CGFloat = 0.07

    private static let bubbles = [
        Bubble(
            center: UnitPoint(x: 0.95, y: 0.05), scale: 0.85, strength: 1,
            start: .topLeading, end: .bottomTrailing
        ),
        Bubble(
            center: UnitPoint(x: -0.05, y: 0.3), scale: 0.65, strength: 0.85,
            start: .topTrailing, end: .bottomLeading
        ),
        Bubble(
            center: UnitPoint(x: 1.05, y: 0.62), scale: 0.55, strength: 0.8,
            start: .bottomLeading, end: .topTrailing
        ),
        Bubble(
            center: UnitPoint(x: 0.1, y: 0.95), scale: 0.9, strength: 0.9,
            start: UnitPoint(x: 0.7, y: 0), end: UnitPoint(x: 0.3, y: 1)
        )
    ]

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                ForEach(Self.bubbles.indices, id: \.self) { index in
                    let bubble = Self.bubbles[index]
                    Circle()
                        .fill(Self.gradient(for: bubble))
                        .frame(width: side * bubble.scale, height: side * bubble.scale)
                        .position(
                            x: proxy.size.width * bubble.center.x,
                            y: proxy.size.height * bubble.center.y
                        )
                }
            }
            .blur(radius: side * Self.blurScale)
        }
        // After the blur, so that the screen edges stay sharp.
        .clipped()
        .background(Color(.systemBackground))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func gradient(for bubble: Bubble) -> LinearGradient {
        LinearGradient(
            colors: [
                Color(.brandLight).opacity(lightOpacity * bubble.strength),
                Color(.brandDark).opacity(darkOpacity * bubble.strength)
            ],
            startPoint: bubble.start,
            endPoint: bubble.end
        )
    }
}

#Preview("Light") {
    SubscriptionBackground()
}

#Preview("Dark") {
    SubscriptionBackground()
        .preferredColorScheme(.dark)
}
