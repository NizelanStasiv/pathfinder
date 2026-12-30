//
//  MapControlButtons.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct MapControlButtons: View {
    let downloadProgress: Double?
    let hasDownloadFailed: Bool
    let onLocate: () -> Void
    let onOfflineMaps: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Button(action: onLocate) {
                icon("location.fill")
            }
            .accessibilityLabel(String(localized: "Show my location"))
            .accessibilityIdentifier("locateMeButton")

            Button(action: onOfflineMaps) {
                icon("arrow.down.circle")
                    .overlay {
                        if let downloadProgress {
                            Circle()
                                .trim(from: 0, to: downloadProgress)
                                .stroke(.tint, lineWidth: 3)
                                .rotationEffect(.degrees(-90))
                                .padding(3)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if hasDownloadFailed {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(.white, .red)
                        }
                    }
            }
            .accessibilityLabel(String(localized: "Offline maps"))
            .accessibilityValue(Text(statusValue ?? ""), isEnabled: statusValue != nil)
            .accessibilityIdentifier("offlineMapsButton")
        }
        .buttonStyle(.plain)
    }

    /// `nil` while idle.
    private var statusValue: String? {
        if let downloadProgress {
            return downloadProgress.formatted(.percent.precision(.fractionLength(0)))
        }
        return hasDownloadFailed ? String(localized: "Download failed") : nil
    }

    private func icon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.title3)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(width: 48, height: 48)
            .background(.regularMaterial, in: Circle())
            .contentShape(Circle())
    }
}
