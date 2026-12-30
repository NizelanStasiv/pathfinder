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
    private(set) var location = LocationSnapshot()
    /// `nil` once the view has applied it.
    private(set) var cameraCommand: MapCameraCommand?
    var isLocationAlertPresented = false
    /// Access is granted, but no fix arrived in time for the waiting route.
    private(set) var isLocationUnavailable = false
    /// The style or a source did not load, so the map may be blank.
    private(set) var hasMapLoadingFailed = false

    /// Owned here so that a download outlives its sheet.
    let offlineMaps: OfflineMapsViewModel

    /// Changes on every camera frame and is read only when the sheet opens.
    @ObservationIgnored private var visibleBounds: OfflineMapBounds?
    @ObservationIgnored private var mapCentre: GeoPoint?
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
    private let routeHistoryStore: any RouteHistoryStoring
    /// `nil` for a guest. Read at the moment of saving.
    private let currentUserID: () -> String?
    /// How many saved paths the user keeps, `nil` for all. Read at the moment of saving.
    private let historyLimit: (String) -> Int?
    /// `false` limits public transport to the free cities.
    private let hasWorldwideTransit: () -> Bool
    /// One per chosen destination, so that a new mode or a retry replaces the entry.
    @ObservationIgnored private var destinationID = UUID()
    /// The last queued save. Each one waits for the one before it.
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var hasCheckedAccessOnOpen = false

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
        historyLimit: @escaping (String) -> Int? = { _ in nil },
        hasWorldwideTransit: @escaping () -> Bool = { true }
    ) {
        self.model = model
        self.routeProvider = routeProvider
        self.locationProvider = locationProvider
        self.transitDirectionsOpener = transitDirectionsOpener
        self.locationTimeout = locationTimeout
        self.routeHistoryStore = routeHistoryStore
        self.currentUserID = currentUserID
        self.historyLimit = historyLimit
        self.hasWorldwideTransit = hasWorldwideTransit
        offlineMaps = OfflineMapsViewModel(provider: offlineMapProvider, keepAlive: downloadKeepAlive)
    }

    convenience init(
        services: MainScreenServices,
        currentUserID: @escaping () -> String? = { nil },
        historyLimit: @escaping (String) -> Int? = { _ in nil },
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
            historyLimit: historyLimit,
            hasWorldwideTransit: hasWorldwideTransit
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

    /// Never delays the route. A failure is logged by the store and not shown.
    private func save(_ route: TravelRoute) {
        guard let destination, let userID = currentUserID() else { return }
        let previous = saveTask
        saveTask = Task { [routeHistoryStore, destinationID, historyLimit] in
            await previous?.value
            try? await routeHistoryStore.save(
                route,
                id: destinationID,
                destination: destination,
                for: userID,
                limit: historyLimit(userID)
            )
        }
    }

    /// Replaces any running request.
    private func requestRoute() {
        routeTask?.cancel()
        routeTask = nil
        routeRequest += 1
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
        switch result {
        case .success(let route):
            routeState = .loaded(route)
            if !routeLine.isEmpty {
                moveCamera(to: .fit(routeLine))
            }
            save(route)
        case .failure(.cancelled):
            // Nobody replaced this request, so the user must be able to retry.
            routeState = .failed(.unknown)
        case .failure(let error):
            routeState = .failed(error)
        }
    }

    // MARK: - Camera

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
    }

    /// Call when the offline maps sheet opens.
    func prepareOfflineMaps() {
        offlineMaps.sheetOpened()
        offlineMaps.select(visibleBounds)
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
