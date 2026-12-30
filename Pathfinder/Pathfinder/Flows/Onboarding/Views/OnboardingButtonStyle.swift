//
//  OnboardingButtonStyle.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// Full-width capsule button: the corner radius is half of the height.
struct OnboardingButtonStyle: ButtonStyle {
    enum Prominence {
        case primary
        case secondary
    }

    @Environment(\.isEnabled) private var isEnabled

    let prominence: Prominence

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(prominence == .primary ? Color.white : Color(.brandDark))
            .background(prominence == .primary ? AnyShapeStyle(.brand) : AnyShapeStyle(Color.white), in: Capsule())
            .overlay {
                if prominence == .secondary {
                    Capsule().strokeBorder(Color(.brandDark), lineWidth: 1)
                }
            }
            .contentShape(Capsule())
            .shadow(color: OnboardingPalette.ink.opacity(0.12), radius: 8, y: 3)
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
    }
}
