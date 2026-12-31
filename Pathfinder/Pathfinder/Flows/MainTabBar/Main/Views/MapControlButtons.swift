//
//  MapControlButtons.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

struct MapControlButtons: View {
    /// The width of the column.
    nonisolated static let buttonSize: CGFloat = 48

    let downloadProgress: Double?
    let hasDownloadFailed: Bool
    let onLocate: () -> Void
    /// `nil` without a path on the map, which hides its button.
    let onShowRoute: (() -> Void)?
    let onOfflineMaps: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            Button(action: onLocate) {
                icon("location.fill")
            }
            .accessibilityLabel(String(localized: "Show my location"))
            .accessibilityIdentifier("locateMeButton")

            if let onShowRoute {
                Button(action: onShowRoute) {
                    icon("point.topleft.down.to.point.bottomright.curvepath")
                }
                .accessibilityLabel(String(localized: "Show the whole path"))
                .accessibilityIdentifier("fitRouteButton")
                .transition(reduceMotion ? .identity : .scale.combined(with: .opacity))
            }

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
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: onShowRoute != nil)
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
            .frame(width: Self.buttonSize, height: Self.buttonSize)
            .background(.regularMaterial, in: Circle())
            .contentShape(Circle())
    }
}
