//
//  MainViewModel.swift
//  Pathfinder
//
//  Created by MacZone on 29.12.2026.
//

import Foundation
import Observation

@Observable
final class MainViewModel {
    private(set) var model: MainModel
    private(set) var travelMode: TravelMode = .walking
    private(set) var destination: GeoPoint?
    private(set) var routeState: RouteState = .idle
    /// When the shown route was saved, `nil` unless it comes from the history.
    private(set) var savedPathDate: Date?
    private(set) var location = LocationSnapshot()
    /// `nil` once the view has applied it.
    private(set) var cameraCommand: MapCameraCommand?
    var isLocationAlertPresented = false
    /// Access is granted, but no fix arrived in time for the waiting route.
    private(set) var isLocationUnavailable = false
    /// The style or a source did not load, so the map may be blank.
    private(set) var hasMapLoadingFailed = false

    /// The saving of the live route on the map.
    let saving: RouteSaving

    /// The token that the map waits for.
    let mapToken: MapTokenViewModel

    /// Owned here so that a download outlives its sheet.
    let offlineMaps: OfflineMapsViewModel

    /// Changes on every camera frame and is read only when the sheet opens.
    @ObservationIgnored private var visibleBounds: OfflineMapBounds?
    @ObservationIgnored private var mapCentre: GeoPoint?
    /// The offline sheet opened before the map reported any area.
    @ObservationIgnored private var isAwaitingBounds = false
    @ObservationIgnored private var routeTask: Task<Void, Never>?
    @ObservationIgnored private var locationWaitTask: Task<Void, Never>?
    @ObservationIgnored private var hasStyleFailed = false
    @ObservationIgnored private var failedSourceIDs: Set<String> = []
    /// Identifies the newest route request, so older results are dropped.
    @ObservationIgnored private var routeRequest = 0
    @ObservationIgnored private var lastCommandID = 0
    /// `true` once the first fix may no longer move the camera.
    @ObservationIgnored private var isInitialCameraSettled = false

    private let routeProvider: any RouteProviding
    private let locationProvider: any LocationProviding
    private let transitDirectionsOpener: any TransitDirectionsOpening
    private let locationTimeout: Duration
    /// `nil` for a guest.
    private let currentUserID: () -> String?
    /// `false` limits public transport to the free cities.
    private let hasWorldwideTransit: () -> Bool
    /// One per chosen destination, so that a new mode or a retry replaces the entry.
    @ObservationIgnored private var destinationID = UUID()
    @ObservationIgnored private var hasCheckedAccessOnOpen = false
    /// Whose history the shown saved path comes from.
    @ObservationIgnored private var savedPathUserID: String?

    var title: String {
        model.title
    }

    /// Observable through what the injected closure reads.
    var isWorldwideTransitUnlocked: Bool {
        hasWorldwideTransit()
    }

    /// What the map draws. Empty without a loaded route.
    var routeSegments: [RouteSegment] {
        guard case .loaded(let route) = routeState else { return [] }
        return RouteSegment.segments(of: route)
    }

    /// Every drawn point, for the camera to fit.
    var routeLine: [GeoPoint] {
        routeSegments.flatMap(\.points)
    }

    /// `true` with a loaded route that has a drawn line, live or saved.
    var canShowRoute: Bool {
        // Unlike `routeLine`, this copies no points.
        !routeSegments.isEmpty
    }

    var isLocationBlocked: Bool {
        location.authorization == .denied || location.authorization == .restricted
    }

    init(
        model: MainModel = MainModel(title: String(localized: "Main")),
        routeProvider: any RouteProviding = InertRouteProvider(),
        locationProvider: any LocationProviding = InertLocationProvider(),
        offlineMapProvider: any OfflineMapProviding = InertOfflineMapProvider(),
        transitDirectionsOpener: any TransitDirectionsOpening = InertTransitDirectionsOpener(),
        downloadKeepAlive: any DownloadKeepingAlive = InertDownloadKeepAlive(),
        locationTimeout: Duration = .seconds(15),
        routeHistoryStore: any RouteHistoryStoring = InertRouteHistoryStore(),
        currentUserID: @escaping () -> String? = { nil },
        hasWorldwideTransit: @escaping () -> Bool = { true },
        mapboxTokens: any MapboxTokenProviding = InertMapboxTokenProvider()
    ) {
        self.model = model
        self.routeProvider = routeProvider
        self.locationProvider = locationProvider
        self.transitDirectionsOpener = transitDirectionsOpener
        self.locationTimeout = locationTimeout
        self.currentUserID = currentUserID
        self.hasWorldwideTransit = hasWorldwideTransit
        saving = RouteSaving(store: routeHistoryStore, currentUserID: currentUserID)
        mapToken = MapTokenViewModel(tokens: mapboxTokens)
        offlineMaps = OfflineMapsViewModel(provider: offlineMapProvider, keepAlive: downloadKeepAlive)
    }

    convenience init(
        services: MainScreenServices,
        currentUserID: @escaping () -> String? = { nil },
        hasWorldwideTransit: @escaping () -> Bool = { true }
    ) {
        self.init(
            routeProvider: services.routeProvider,
            locationProvider: services.locationProvider,
            offlineMapProvider: services.offlineMapProvider,
            transitDirectionsOpener: services.transitDirectionsOpener,
            downloadKeepAlive: services.downloadKeepAlive,
            routeHistoryStore: services.routeHistoryStore,
            currentUserID: currentUserID,
            hasWorldwideTransit: hasWorldwideTransit,
            mapboxTokens: services.mapboxTokens
        )
    }

    isolated deinit {
        routeTask?.cancel()
        locationWaitTask?.cancel()
    }

    // MARK: - Location

    /// Runs until the calling task is cancelled.
    func observeLocation() async {
        locationProvider.requestAuthorization()
        // Without observation no fix can arrive, so the wait is not timed.
        defer { stopLocationWait() }
        for await snapshot in locationProvider.updates() {
            apply(snapshot)
        }
    }

    func locateUser() {
        switch location.authorization {
        case .notDetermined:
            locationProvider.requestAuthorization()
        case .authorized:
            isInitialCameraSettled = true
            moveCamera(to: .followUser)
        case .denied, .restricted:
            isLocationAlertPresented = true
        }
    }

    private func apply(_ snapshot: LocationSnapshot) {
        location = snapshot
        checkAccess()
        // Access may have been granted or withdrawn while a route waits.
        defer { updateLocationWait() }
        guard let point = snapshot.location else { return }

        if !isInitialCameraSettled {
            isInitialCameraSettled = true
            if destination == nil {
                // An approximate fix is only good to a few kilometres.
                moveCamera(to: .center(point, zoom: snapshot.isAccuracyReduced ? 11 : 15))
            }
        }
        // Later fixes never request the route again, except that one may move a
        // locked trip into a free city. An approximate fix counts too: it may be
        // the only kind the user allows.
        if routeState == .waitingForLocation || isLockedTripFree(from: snapshot) {
            requestRoute()
        }
    }

    private func isLockedTripFree(from snapshot: LocationSnapshot) -> Bool {
        guard routeState == .transitLocked,
              let origin = snapshot.location,
              let destination
        else { return false }
        return FreeTransitCity.isFreeTrip(from: origin, to: destination)
    }

    /// Alerts when the map opens without access. A refusal that comes later is
    /// the answer to the system prompt, so it is not followed by another alert.
    private func checkAccess() {
        if !hasCheckedAccessOnOpen {
            hasCheckedAccessOnOpen = true
            if isLocationBlocked {
                isLocationAlertPresented = true
            }
        }
        if location.authorization == .authorized, isLocationAlertPresented {
            isLocationAlertPresented = false
        }
    }

    // MARK: - Route

    /// The way to choose a destination without a long press.
    func setDestinationAtMapCentre() {
        guard let mapCentre else { return }
        setDestination(mapCentre)
    }

    func setDestination(_ point: GeoPoint) {
        guard point.isValid else { return }
        destination = point
        destinationID = UUID()
        stopLocationWait()
        requestRoute()
        askForAccessIfMissing()
    }

    func selectTravelMode(_ mode: TravelMode) {
        guard mode != travelMode else { return }
        travelMode = mode
        requestRoute()
    }

    func clearDestination() {
        destination = nil
        requestRoute()
    }

    func retryRoute() {
        stopLocationWait()
        requestRoute()
    }

    /// Call when `isWorldwideTransitUnlocked` changes. Only a locked route is
    /// requested; a route that is already there stays.
    func transitAccessChanged() {
        guard routeState == .transitLocked, hasWorldwideTransit() else { return }
        requestRoute()
    }

    func openInAppleMaps() {
        guard let destination else { return }
        transitDirectionsOpener.openTransitDirections(to: destination)
    }

    /// Shows a saved path as it is, without requesting or saving it again.
    func showSavedRoute(_ entry: RouteHistoryEntry) {
        routeTask?.cancel()
        routeTask = nil
        routeRequest += 1
        stopLocationWait()
        // The first fix must not move the camera away from the path.
        isInitialCameraSettled = true
        destination = entry.destination
        // A later request must not overwrite the saved entry.
        destinationID = UUID()
        travelMode = entry.route.mode
        savedPathDate = entry.savedAt
        savedPathUserID = currentUserID()
        saving.hide()
        routeState = .loaded(entry.route)
        showRoute()
    }

    /// The user is not observable, so call this when it may have changed.
    /// A saved path never stays on the map for anyone but its owner.
    func clearSavedRouteOfPreviousUser() {
        guard savedPathDate != nil, currentUserID() != savedPathUserID else { return }
        clearDestination()
    }

    /// No route can be built without the user's location.
    private func askForAccessIfMissing() {
        switch location.authorization {
        case .notDetermined:
            locationProvider.requestAuthorization()
        case .denied, .restricted:
            isLocationAlertPresented = true
        case .authorized:
            break
        }
    }

    /// Replaces any running request.
    private func requestRoute() {
        routeTask?.cancel()
        routeTask = nil
        routeRequest += 1
        savedPathDate = nil
        saving.hide()
        defer { updateLocationWait() }

        guard let destination else {
            routeState = .idle
            return
        }
        guard let origin = location.location else {
            routeState = .waitingForLocation
            return
        }

        if travelMode == .transit,
           !hasWorldwideTransit(),
           !FreeTransitCity.isFreeTrip(from: origin, to: destination) {
            routeState = .transitLocked
            return
        }

        routeState = .loading
        let request = routeRequest
        let mode = travelMode
        routeTask = Task { [weak self, routeProvider] in
            do {
                let route = try await routeProvider.route(from: origin, to: destination, mode: mode)
                self?.finish(request, with: .success(route))
            } catch {
                self?.finish(request, with: .failure(RouteError(error)))
            }
        }
    }

    /// Times the wait for a first fix. The route stays `waitingForLocation`,
    /// so a later fix still builds it.
    private func updateLocationWait() {
        guard routeState == .waitingForLocation, location.authorization == .authorized else {
            stopLocationWait()
            return
        }
        guard locationWaitTask == nil else { return }
        locationWaitTask = Task { [weak self, locationTimeout] in
            // Throws only when cancelled.
            guard (try? await Task.sleep(for: locationTimeout)) != nil, !Task.isCancelled else { return }
            self?.isLocationUnavailable = true
        }
    }

    private func stopLocationWait() {
        locationWaitTask?.cancel()
        locationWaitTask = nil
        if isLocationUnavailable {
            isLocationUnavailable = false
        }
    }

    private func finish(_ request: Int, with result: Result<TravelRoute, RouteError>) {
        guard request == routeRequest else { return }
        // A route request may have fetched the token that the map lacks.
        mapToken.refresh()
        switch result {
        case .success(let route):
            routeState = .loaded(route)
            showRoute()
            if let destination {
                saving.show(route, id: destinationID, destination: destination)
            }
        case .failure(.cancelled):
            // Nobody replaced this request, so the user must be able to retry.
            routeState = .failed(.unknown)
        case .failure(let error):
            routeState = .failed(error)
        }
    }

    // MARK: - Camera

    /// Fits the whole drawn route. Does nothing without one.
    func showRoute() {
        let line = routeLine
        guard !line.isEmpty else { return }
        moveCamera(to: .fit(line))
    }

    func cameraCommandApplied(_ id: MapCameraCommand.ID) {
        guard cameraCommand?.id == id else { return }
        cameraCommand = nil
    }

    /// The user panned, zoomed, rotated or tilted the map.
    func userMovedMap() {
        isInitialCameraSettled = true
    }

    func mapCentreChanged(_ centre: GeoPoint) {
        mapCentre = centre
    }

    /// Pass the source for a source failure, `nil` for a style failure.
    func mapLoadingFailed(sourceID: String? = nil) {
        if let sourceID {
            failedSourceIDs.insert(sourceID)
        } else {
            hasStyleFailed = true
        }
        hasMapLoadingFailed = true
    }

    func mapStyleLoaded() {
        hasStyleFailed = false
        failedSourceIDs = []
        hasMapLoadingFailed = false
    }

    /// Arrives for every tile, so it writes observed state only on recovery.
    func mapSourceLoaded(_ sourceID: String) {
        guard failedSourceIDs.remove(sourceID) != nil else { return }
        if failedSourceIDs.isEmpty, !hasStyleFailed {
            hasMapLoadingFailed = false
        }
    }

    func visibleBoundsChanged(_ bounds: OfflineMapBounds) {
        visibleBounds = bounds
        // The map appeared behind the open sheet. It follows the camera until
        // the sheet closes, as the first area may precede the camera move.
        if isAwaitingBounds, offlineMaps.isSheetOpen {
            offlineMaps.select(bounds)
        }
    }

    /// Call when the offline maps sheet opens.
    func prepareOfflineMaps() {
        offlineMaps.sheetOpened()
        offlineMaps.select(visibleBounds)
        isAwaitingBounds = visibleBounds == nil
    }

    func showRegion(_ region: OfflineMapRegion) {
        guard let bounds = region.bounds, bounds.isValid else { return }
        isInitialCameraSettled = true
        moveCamera(to: .fit([bounds.southWest, bounds.northEast]))
    }

    private func moveCamera(to target: MapCameraCommand.Target) {
        lastCommandID += 1
        cameraCommand = MapCameraCommand(id: lastCommandID, target: target)
    }
}
