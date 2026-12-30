//
//  MainView.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import SwiftUI
import UIKit

struct MainView: View {
    @State private var viewModel: MainViewModel
    @State private var isOfflineMapsPresented = false
    @State private var isShowingSubscription = false
    @State private var containerHeight: CGFloat = 0
    @State private var topHeight: CGFloat = 0
    @State private var bottomHeight: CGFloat = 0
    @State private var attributionHeight: CGFloat = 0
    @Environment(\.openURL) private var openURL

    private let mapRendering: MapRendering
    private let makeSubscriptionViewModel: () -> SubscriptionViewModel
    private let onLogin: () -> Void

    init(
        viewModel: MainViewModel = MainViewModel(),
        mapRendering: MapRendering = .placeholder,
        makeSubscriptionViewModel: @escaping () -> SubscriptionViewModel = { SubscriptionViewModel() },
        onLogin: @escaping () -> Void = {}
    ) {
        _viewModel = State(initialValue: viewModel)
        self.mapRendering = mapRendering
        self.makeSubscriptionViewModel = makeSubscriptionViewModel
        self.onLogin = onLogin
    }

    var body: some View {
        NavigationStack {
            ZStack {
                map
                overlays
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mainScreen")
            .navigationTitle(viewModel.title)
            .toolbarVisibility(.hidden, for: .navigationBar)
        }
        .task { await viewModel.observeLocation() }
        .onChange(of: announcedRoute) { _, route in
            if let announcement = route.state.announcement {
                AccessibilityNotification.Announcement(announcement).post()
            }
        }
        .onChange(of: viewModel.isLocationUnavailable) { _, isUnavailable in
            if isUnavailable {
                AccessibilityNotification.Announcement(RoutePanelView.locationUnavailableMessage).post()
            }
        }
        // A purchase, or a plan that was read late, unlocks a waiting route.
        .onChange(of: viewModel.isWorldwideTransitUnlocked) {
            viewModel.transitAccessChanged()
        }
        .subscriptionSheet(
            isPresented: $isShowingSubscription,
            makeViewModel: makeSubscriptionViewModel,
            onLogin: onLogin
        )
        .sheet(isPresented: $isOfflineMapsPresented) {
            OfflineMapsView(viewModel: viewModel.offlineMaps) { region in
                viewModel.showRegion(region)
                isOfflineMapsPresented = false
            }
        }
        .alert(locationAlertTitle, isPresented: $viewModel.isLocationAlertPresented) {
            if isLocationRestricted {
                // Settings may not be able to lift a restriction.
                Button(String(localized: "OK"), role: .cancel) {}
            } else {
                Button(String(localized: "Open Settings"), action: openSettings)
                Button(String(localized: "Cancel"), role: .cancel) {}
            }
        } message: {
            Text(locationAlertMessage)
        }
    }

    /// A change of either value is announced once. Another destination can
    /// leave the state locked, so the locked state carries its destination.
    private nonisolated struct AnnouncedRoute: Equatable {
        let state: RouteState
        let lockedDestination: GeoPoint?
    }

    private var announcedRoute: AnnouncedRoute {
        AnnouncedRoute(
            state: viewModel.routeState,
            lockedDestination: viewModel.routeState == .transitLocked ? viewModel.destination : nil
        )
    }

    private var isLocationRestricted: Bool {
        viewModel.location.authorization == .restricted
    }

    private var locationAlertTitle: String {
        isLocationRestricted
            ? String(localized: "Location access is restricted")
            : String(localized: "Location access is off")
    }

    private var locationAlertMessage: String {
        isLocationRestricted
            ? String(localized: "Location is required to build routes, and it is restricted on this device.")
            : String(localized: "Location is required to build routes. Allow location access in Settings.")
    }

    private var map: some View {
        MainMapView(
            rendering: mapRendering,
            destination: viewModel.destination,
            routeSegments: viewModel.routeSegments,
            showsUserLocation: viewModel.location.authorization == .authorized,
            cameraCommand: viewModel.cameraCommand,
            // Moves the logo, attribution and camera centre clear of the overlays.
            overlayInsets: EdgeInsets(top: topHeight, leading: 0, bottom: bottomHeight, trailing: 0),
            onCameraCommandApplied: { viewModel.cameraCommandApplied($0) },
            onLongPress: { viewModel.setDestination($0) },
            onVisibleBoundsChange: { viewModel.visibleBoundsChanged($0) },
            onCentreChange: { viewModel.mapCentreChanged($0) },
            onUserMove: { viewModel.userMovedMap() },
            onLoadingFailure: { viewModel.mapLoadingFailed(sourceID: $0) },
            onSourceLoad: { viewModel.mapSourceLoaded($0) },
            onStyleLoad: { viewModel.mapStyleLoaded() }
        )
    }

    /// Only the controls take touches, the space between them belongs to the map.
    private var overlays: some View {
        VStack(spacing: 8) {
            TransportPicker(selection: viewModel.travelMode) { viewModel.selectTravelMode($0) }
                .padding(.top, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topHeight = $0 }
            MapControlButtons(
                downloadProgress: viewModel.offlineMaps.downloadProgress,
                hasDownloadFailed: viewModel.offlineMaps.hasUnseenDownloadFailure,
                onLocate: { viewModel.locateUser() },
                onOfflineMaps: {
                    viewModel.prepareOfflineMaps()
                    isOfflineMapsPresented = true
                }
            )
            .frame(maxWidth: .infinity, alignment: .trailing)
            Spacer(minLength: 0)
            bottomOverlay
        }
        .padding(.horizontal, 12)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { containerHeight = $0 }
    }

    private var showsTransitRoute: Bool {
        guard case .loaded(let route) = viewModel.routeState else { return false }
        return route.mode == .transit
    }

    private var bottomOverlay: some View {
        VStack(spacing: 8) {
            panels
            if showsTransitRoute {
                TransitAttributionLink()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { attributionHeight = $0 }
            }
        }
        // Keeps the panel from stretching across an iPad or a landscape phone.
        .frame(maxWidth: 560)
        .padding(.bottom, 8)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomHeight = $0 }
    }

    private var panels: some View {
        // The attribution below takes its share of the same limit.
        let attribution = showsTransitRoute ? attributionHeight + 8 : 0
        return BoundedScrollView(maxHeight: max(containerHeight * 0.45 - attribution, 0)) {
            VStack(spacing: 8) {
                if viewModel.hasMapLoadingFailed {
                    MapNoticeView()
                }
                LocationNoticeView(location: viewModel.location, onOpenSettings: openSettings)
                RoutePanelView(
                    destination: viewModel.destination,
                    state: viewModel.routeState,
                    mode: viewModel.travelMode,
                    isLocationBlocked: viewModel.isLocationBlocked,
                    isLocationUnavailable: viewModel.isLocationUnavailable,
                    isLocationRestricted: isLocationRestricted,
                    onClear: { viewModel.clearDestination() },
                    onRetry: { viewModel.retryRoute() },
                    onOpenInAppleMaps: { viewModel.openInAppleMaps() },
                    onSetDestinationAtCentre: { viewModel.setDestinationAtMapCentre() },
                    onShowSubscription: { isShowingSubscription = true }
                )
            }
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

#Preview {
    MainView()
}
