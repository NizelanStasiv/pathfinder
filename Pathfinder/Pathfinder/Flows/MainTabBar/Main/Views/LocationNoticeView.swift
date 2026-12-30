//
//  LocationNoticeView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// Explains why the location is missing or imprecise. Empty otherwise.
struct LocationNoticeView: View {
    let location: LocationSnapshot
    let onOpenSettings: () -> Void

    var body: some View {
        if let message {
            VStack(alignment: .leading, spacing: 8) {
                Label(message, systemImage: "location.slash")
                    .font(.subheadline)
                // Settings may not be able to lift a restriction.
                if location.authorization != .restricted {
                    Button(String(localized: "Open Settings"), action: onOpenSettings)
                        .font(.subheadline.bold())
                }
            }
            .overlayCard()
        }
    }

    private var message: String? {
        switch location.authorization {
        case .denied:
            String(localized: "Location access is off. Routes cannot be built without your location.")
        case .restricted:
            String(localized: "Location access is restricted on this device. Routes cannot be built without your location.")
        case .authorized where location.isAccuracyReduced:
            String(localized: "Precise Location is off, so routes may start in the wrong place.")
        case .authorized, .notDetermined:
            nil
        }
    }
}
