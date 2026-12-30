//
//  MapNoticeView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct MapNoticeView: View {
    var body: some View {
        Label(
            String(localized: "The map couldn't load fully. Check your internet connection."),
            systemImage: "wifi.exclamationmark"
        )
        .font(.subheadline)
        .overlayCard()
    }
}
