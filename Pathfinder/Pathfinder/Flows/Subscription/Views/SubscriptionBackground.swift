//
//  SubscriptionBackground.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

/// Translucent circles in the brand color, partly off screen. Use it as a
/// background, so that it takes no part in the layout.
struct SubscriptionBackground: View {
    private struct Bubble {
        /// Center as a fraction of the size.
        let center: UnitPoint
        /// Diameter as a fraction of the shorter side.
        let scale: CGFloat
        let opacity: Double
    }

    private static let bubbles = [
        Bubble(center: UnitPoint(x: 0.95, y: 0.05), scale: 0.85, opacity: 0.28),
        Bubble(center: UnitPoint(x: -0.05, y: 0.3), scale: 0.65, opacity: 0.2),
        Bubble(center: UnitPoint(x: 1.05, y: 0.62), scale: 0.55, opacity: 0.18),
        Bubble(center: UnitPoint(x: 0.1, y: 0.95), scale: 0.9, opacity: 0.22)
    ]

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                ForEach(Self.bubbles.indices, id: \.self) { index in
                    let bubble = Self.bubbles[index]
                    Circle()
                        .fill(.brand)
                        .opacity(bubble.opacity)
                        .frame(width: side * bubble.scale, height: side * bubble.scale)
                        .position(
                            x: proxy.size.width * bubble.center.x,
                            y: proxy.size.height * bubble.center.y
                        )
                }
            }
        }
        .clipped()
        .background(Color(.systemBackground))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview {
    SubscriptionBackground()
}
