//
//  MapCapsule.swift
//  Pathfinder
//
//  Created by MacZone on 30.12.2026.
//

import SwiftUI

extension View {
    /// The look shared by the dropdown buttons at the top of the map.
    func mapCapsule() -> some View {
        font(.headline)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minWidth: 44, minHeight: 44)
            .background(.regularMaterial, in: Capsule())
            .contentShape(Capsule())
    }
}
