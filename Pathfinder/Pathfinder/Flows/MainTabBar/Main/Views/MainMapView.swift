//
//  MainMapView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// Chooses between the Mapbox map and a placeholder that stays offline.
struct MainMapView: View {
    let rendering: MapRendering
    /// Read only when rendering with Mapbox.
    let tokenState: MapTokenViewModel.State
    let destination: GeoPoint?
    let routeSegments: [RouteSegment]
    let showsUserLocation: Bool
    let cameraCommand: MapCameraCommand?
    let overlayInsets: EdgeInsets
    let onCameraCommandApplied: (MapCameraCommand.ID) -> Void
    let onLongPress: (GeoPoint) -> Void
    let onVisibleBoundsChange: (OfflineMapBounds) -> Void
    let onCentreChange: (GeoPoint) -> Void
    let onUserMove: () -> Void
    /// The source that failed, `nil` for the style.
    let onLoadingFailure: (String?) -> Void
    let onSourceLoad: (String) -> Void
    let onStyleLoad: () -> Void

    var body: some View {
        switch rendering {
        case .mapbox where tokenState == .available:
            MapboxMapView(
                destination: destination,
                routeSegments: routeSegments,
                showsUserLocation: showsUserLocation,
                cameraCommand: cameraCommand,
                overlayInsets: overlayInsets,
                onCameraCommandApplied: onCameraCommandApplied,
                onLongPress: onLongPress,
                onVisibleBoundsChange: onVisibleBoundsChange,
                onCentreChange: onCentreChange,
                onUserMove: onUserMove,
                onLoadingFailure: onLoadingFailure,
                onSourceLoad: onSourceLoad,
                onStyleLoad: onStyleLoad
            )
            .ignoresSafeArea()
        case .mapbox:
            pendingMap
        case .placeholder:
            placeholder
        }
    }

    /// Stands in until there is a token.
    private var pendingMap: some View {
        ZStack {
            background
                .ignoresSafeArea()
                .accessibilityHidden(true)
            if tokenState == .loading {
                ProgressView()
                    .accessibilityLabel(String(localized: "Loading map"))
                    .accessibilityIdentifier("mapLoadingIndicator")
            }
        }
    }

    private var background: Color {
        Color(.secondarySystemBackground)
    }

    private var placeholder: some View {
        background
            #if DEBUG
            // UI tests choose a fixed destination without a real map.
            .onLongPressGesture {
                onLongPress(GeoPoint(latitude: 50.4590, longitude: 30.5200))
            }
            #endif
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}
