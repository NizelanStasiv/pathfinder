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
    @State private var history: RouteHistoryViewModel
    @State private var isOfflineMapsPresented = false
    @State private var isShowingSubscription = false
    @State private var containerHeight: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var topHeight: CGFloat = 0
    @State private var bottomHeight: CGFloat = 0
    @State private var attributionHeight: CGFloat = 0
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private let mapRendering: MapRendering
    private let makeSubscriptionViewModel: () -> SubscriptionViewModel
    private let onLogin: () -> Void

    init(
        viewModel: MainViewModel = MainViewModel(),
        mapRendering: MapRendering = .placeholder,
        historyViewModel: RouteHistoryViewModel = RouteHistoryViewModel(),
        makeSubscriptionViewModel: @escaping () -> SubscriptionViewModel = { SubscriptionViewModel() },
        onLogin: @escaping () -> Void = {}
    ) {
        _viewModel = State(initialValue: viewModel)
        _history = State(initialValue: historyViewModel)
        self.mapRendering = mapRendering
        self.makeSubscriptionViewModel = makeSubscriptionViewModel
        self.onLogin = onLogin
    }

    var body: some View {
        NavigationStack {
            ZStack {
                map
                overlays
                if history.isPresented {
                    dismissLayer
                }
                topLayer
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: history.isPresented)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mainScreen")
            .navigationTitle(viewModel.title)
            .toolbarVisibility(.hidden, for: .navigationBar)
        }
        .task { await viewModel.observeLocation() }
        .task(id: history.streamID) { await history.observe() }
        .onAppear {
            history.refreshUser()
            viewModel.clearSavedRouteOfPreviousUser()
            // Saving may have been turned on on the Account tab.
            viewModel.saving.refresh()
        }
        // Also when the observation is what notices the change.
        .onChange(of: history.userID) {
            viewModel.clearSavedRouteOfPreviousUser()
            viewModel.saving.refresh()
        }
        .onDisappear {
            // The confirmation covers this view, which must not dismiss it.
            if history.pendingDeletion == nil {
                history.close()
            }
        }
        .fullScreenCover(item: pendingDeletion) { _ in
            DeletePathPopup(
                isDontAskAgainChecked: $history.isDontAskAgainChecked,
                onDelete: { Task { await history.confirmDeletion() } },
                onCancel: { history.cancelDeletion() }
            )
            .presentationBackground(.clear)
        }
        // The popup appears in place instead of sliding up with its dimming.
        .transaction(value: history.pendingDeletion?.id) { $0.disablesAnimations = true }
        .alert(String(localized: "Couldn't delete the path"), isPresented: $history.hasDeletionFailed) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(String(localized: "Please try again."))
        }
        .onChange(of: announcedRoute) { _, route in
            if let announcement = route.state.announcement {
                AccessibilityNotification.Announcement(announcement).post()
            }
        }
        .onChange(of: viewModel.saving.hasFailed) { _, hasFailed in
            if hasFailed {
                AccessibilityNotification.Announcement(RouteSavingRow.failureMessage).post()
            }
        }
        .onChange(of: viewModel.saving.isOfferVisible) { _, isVisible in
            if isVisible {
                // Low priority waits for the route announcement instead of cutting it off.
                var announcement = AttributedString(RouteSavingRow.offerMessage)
                announcement.accessibilitySpeechAnnouncementPriority = .low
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
            overlayInsets: mapInsets,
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
        ZStack(alignment: .topTrailing) {
            bottomOverlay
                // In a short window the panel is docked at the side, so that
                // the map stays visible next to it.
                .frame(maxWidth: isPanelBesideButtons ? dockedPanelWidth : .infinity)
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: isPanelBesideButtons ? .bottomLeading : .bottom
                )
            MapControlButtons(
                downloadProgress: viewModel.offlineMaps.downloadProgress,
                hasDownloadFailed: viewModel.offlineMaps.hasUnseenDownloadFailure,
                onLocate: { viewModel.locateUser() },
                onShowRoute: viewModel.canShowRoute ? { viewModel.showRoute() } : nil,
                onOfflineMaps: {
                    viewModel.prepareOfflineMaps()
                    isOfflineMapsPresented = true
                }
            )
        }
        .padding(.horizontal, 12)
        // Below the top bar, which is a layer of its own.
        .padding(.top, topHeight + 8)
        // The available size, even if the content asks for more.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .bottom)
        .onGeometryChange(for: CGSize.self) { $0.size } action: {
            containerWidth = $0.width
            containerHeight = $0.height
        }
        .accessibilityHidden(history.isPresented)
    }

    /// `true` where the map controls and the panel do not fit one above the
    /// other. The container's size does not depend on this, so it cannot oscillate.
    private var isPanelBesideButtons: Bool {
        containerHeight > 0 && (verticalSizeClass == .compact || containerHeight < 450)
    }

    /// Under half of the width, but not too narrow to read in a small window.
    private var dockedPanelWidth: CGFloat {
        let controls = MapControlButtons.buttonSize + 8
        let narrowest = min(260, max(containerWidth - 24 - controls, 0))
        return max(min(containerWidth * 0.45, 380), narrowest)
    }

    /// What the overlays cover, measured from the safe area: the map adds it to
    /// its own safe area and keeps the camera and its ornaments inside.
    private var mapInsets: EdgeInsets {
        guard isPanelBesideButtons else {
            return EdgeInsets(top: topHeight, leading: 0, bottom: bottomHeight, trailing: 0)
        }
        return EdgeInsets(
            top: topHeight,
            // Up to the panel's trailing edge, past the horizontal padding.
            leading: 12 + dockedPanelWidth,
            bottom: 0,
            trailing: 12 + MapControlButtons.buttonSize
        )
    }

    /// Covers the map and its overlays, so that a tap only closes the history.
    private var dismissLayer: some View {
        Color.black.opacity(0.15)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { history.close() }
            .accessibilityHidden(true)
            .transition(.opacity)
    }

    /// The dropdown buttons and the open history.
    private var topLayer: some View {
        VStack(spacing: 8) {
            topBar
                .padding(.top, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topHeight = $0 }
            if history.isPresented {
                historyPanel
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .transition(
                        reduceMotion
                            ? .identity
                            : .scale(scale: 0.9, anchor: .topTrailing).combined(with: .opacity)
                    )
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(history.isPresented ? .isModal : [])
        .accessibilityAction(.escape) { history.close() }
    }

    /// Titles are left out, history first, when both do not fit.
    private var topBar: some View {
        ViewThatFits(in: .horizontal) {
            topBar(isTransportCompact: false, isHistoryCompact: false)
            topBar(isTransportCompact: false, isHistoryCompact: true)
            topBar(isTransportCompact: true, isHistoryCompact: true)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func topBar(isTransportCompact: Bool, isHistoryCompact: Bool) -> some View {
        HStack(spacing: 8) {
            TransportPicker(
                selection: viewModel.travelMode,
                onSelect: {
                    history.close()
                    viewModel.selectTravelMode($0)
                },
                isCompact: isTransportCompact
            )
            Spacer(minLength: 8)
            HistoryPicker(
                availability: history.availability,
                isExpanded: history.isPresented,
                isCompact: isHistoryCompact,
                onToggle: { history.togglePanel() }
            )
        }
    }

    private var historyPanel: some View {
        HistoryPanel(
            entries: history.entries,
            hasError: history.hasStreamError,
            isRetrying: history.isRetrying,
            maxHeight: containerHeight * 0.5,
            onSelect: { entry in
                history.close()
                viewModel.showSavedRoute(entry)
            },
            onDelete: { entry in Task { await history.requestDeletion(of: entry) } },
            onReachEnd: { history.loadMore() },
            onRetry: { history.retry() },
            hiddenBeyond: history.hasHiddenEntries ? history.visibleLimit : nil,
            onShowSubscription: {
                history.close()
                isShowingSubscription = true
            }
        )
    }

    private var pendingDeletion: Binding<RouteHistoryEntry?> {
        Binding(
            get: { history.pendingDeletion },
            set: { entry in
                if entry == nil {
                    history.cancelDeletion()
                }
            }
        )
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
        // A short window gives the panel all the room below the top bar, as 45%
        // of it would hide most of the content.
        let limit = isPanelBesideButtons ? containerHeight - topHeight - 16 : containerHeight * 0.45
        return BoundedScrollView(maxHeight: max(limit - attribution, 0)) {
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
                    savedAt: viewModel.savedPathDate,
                    isSaveOffered: viewModel.saving.isOfferVisible,
                    hasSaveFailed: viewModel.saving.hasFailed,
                    canRetrySaving: viewModel.saving.canRetry,
                    onAcceptSaving: { viewModel.saving.acceptOffer() },
                    onDeclineSaving: { viewModel.saving.declineOffer() },
                    onRetrySaving: { viewModel.saving.retry() },
                    onShowSubscription: { isShowingSubscription = true }
                )
            }
        }
        .scrollIndicatorsFlash(trigger: viewModel.saving.isOfferVisible)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

#Preview {
    MainView()
}

#if DEBUG
#Preview("With history") {
    MainView(historyViewModel: RouteHistoryViewModel(
        store: SampleRouteHistoryStore(),
        currentUserID: { SampleAuthenticationService.userID }
    ))
}
#endif
