//
//  OverlayCard.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

extension View {
    /// The background shared by the panels over the map.
    func overlayCard() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}
