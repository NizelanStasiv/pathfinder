//
//  RoutePanelView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI

/// A hint without a destination, otherwise the state of the route to it. Empty
/// without a destination and a map.
struct RoutePanelView: View {
    let destination: GeoPoint?
    let state: RouteState
    let mode: TravelMode
    let isLocationBlocked: Bool
    let isLocationUnavailable: Bool
    /// Access is blocked in a way that the user may be unable to change.
    var isLocationRestricted = false
    /// The hint and its action need a map to touch.
    var isMapAvailable = true
    let onClear: () -> Void
    let onRetry: () -> Void
    let onOpenInAppleMaps: () -> Void
    let onSetDestinationAtCentre: () -> Void
    /// Set when the loaded route is a saved path.
    var savedAt: Date? = nil
    var isSaveOffered = false
    var hasSaveFailed = false
    var canRetrySaving = true
    var onAcceptSaving: () -> Void = {}
    var onDeclineSaving: () -> Void = {}
    var onRetrySaving: () -> Void = {}
    var onShowSubscription: () -> Void = {}

    static var locationUnavailableMessage: String {
        String(localized: "Your location is not available right now.")
    }

    var body: some View {
        if destination != nil {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                    clearButton
                }
            }
            .overlayCard()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("routePanel")
        } else if isMapAvailable {
            Label(String(localized: "Touch and hold the map to choose a destination."), systemImage: "hand.tap")
                .font(.subheadline)
                .overlayCard()
                .accessibilityElement(children: .combine)
                .accessibilityAction(
                    named: String(localized: "Set destination at map centre"),
                    onSetDestinationAtCentre
                )
        }
    }

    private var clearButton: some View {
        Button(action: onClear) {
            Image(systemName: "xmark.circle.fill")
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Clear route"))
        .accessibilityIdentifier("clearRouteButton")
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .idle:
            Label(mode.title, systemImage: mode.systemImage)
        case .waitingForLocation:
            if isLocationRestricted {
                Text(String(localized: "Location is restricted on this device, so a route cannot be built."))
            } else if isLocationBlocked {
                Text(String(localized: "Allow location access to build a route."))
            } else if isLocationUnavailable {
                retryable(Self.locationUnavailableMessage, systemImage: "location.slash")
            } else {
                progress(String(localized: "Waiting for your location"))
            }
        case .loading:
            progress(String(localized: "Building route"))
        case .transitLocked:
            transitLocked
        case .loaded(let route):
            summary(of: route)
        case .failed(let error):
            failure(error)
        }
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(text)
        }
    }

    private func summary(of route: TravelRoute) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let savedAt {
                Text(String(localized: "Saved path \u{00B7} \(RouteFormatting.savedDate(savedAt))"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("savedPathDate")
            }
            Label(RouteFormatting.travelTime(route.duration), systemImage: route.mode.systemImage)
                .font(.title3.bold())
                .accessibilityIdentifier("routeDuration")
            if let distance = route.distance {
                Text(RouteFormatting.distance(distance))
                    .foregroundStyle(.secondary)
            }
            // Above the journey details, so that it is seen without scrolling.
            RouteSavingRow(
                isOfferVisible: isSaveOffered,
                hasFailed: hasSaveFailed,
                canRetry: canRetrySaving,
                onAccept: onAcceptSaving,
                onDecline: onDeclineSaving,
                onRetry: onRetrySaving
            )
            if route.mode == .transit {
                TransitSummaryView(
                    route: route,
                    onRetry: onRetry,
                    onOpenInAppleMaps: onOpenInAppleMaps,
                    isSaved: savedAt != nil
                )
            }
        }
    }

    @ViewBuilder
    private func failure(_ error: RouteError) -> some View {
        if let message = error.message {
            VStack(alignment: .leading, spacing: 8) {
                retryable(message, systemImage: "exclamationmark.triangle")
                if error == .transitUnavailable {
                    appleMapsButton
                }
            }
        }
    }

    private var transitLocked: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(RouteState.transitLockedMessage, systemImage: "lock")
                .font(.subheadline)
            Button(String(localized: "See Pathfinder Pro"), action: onShowSubscription)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("seePathfinderProButton")
            appleMapsButton
        }
    }

    private func retryable(_ message: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(message, systemImage: systemImage)
                .font(.subheadline)
            Button(String(localized: "Retry"), action: onRetry)
                .buttonStyle(.bordered)
        }
    }

    private var appleMapsButton: some View {
        Button(String(localized: "Open in Apple Maps"), systemImage: "map", action: onOpenInAppleMaps)
            .buttonStyle(.bordered)
    }
}
