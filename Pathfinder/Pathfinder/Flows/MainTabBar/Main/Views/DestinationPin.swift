//
//  DestinationPin.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// A badge on a stem. The bottom of the stem marks the exact point, so the view
/// must be anchored at its bottom.
struct DestinationPin: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: -4) {
            Image(systemName: "mappin.circle.fill")
                .font(.system(size: 36))
                .foregroundStyle(.white, Color(.brandDark))
            PinTip()
                .fill(Color(.brandDark))
                .frame(width: 14, height: 14)
        }
        // A light halo, because dark green gets lost on the night map.
        .compositingGroup()
        .shadow(color: colorScheme == .dark ? .white : .clear, radius: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Destination"))
    }
}

/// A triangle that points down.
private struct PinTip: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#Preview {
    DestinationPin()
}
