import XCTest
@testable import Pathfinder

@MainActor
final class MainViewModelTests: XCTestCase {

    func testInit_withoutArgument_usesDefaultTitle() {
        let viewModel = MainViewModel()

        XCTAssertEqual(viewModel.title, "Main")
        XCTAssertEqual(viewModel.model, MainModel(title: "Main"))
    }

    func testInit_withModel_exposesInjectedModelAndTitle() {
        let model = MainModel(title: "Injected title")

        let viewModel = MainViewModel(model: model)

        XCTAssertEqual(viewModel.model, model)
        XCTAssertEqual(viewModel.title, "Injected title")
    }

    func testTitle_withEmptyModelTitle_isEmpty() {
        let viewModel = MainViewModel(model: MainModel(title: ""))

        XCTAssertEqual(viewModel.title, "")
    }
}

/// Location, route and camera state transitions.
@MainActor
final class MainViewModelRoutingTests: XCTestCase {

    private var routes: FakeRouteProvider!
    private var locations: FakeLocationProvider!
    private var opener: FakeTransitOpener!
    private var viewModel: MainViewModel!
    private var observation: Task<Void, Never>?

    override func setUp() async throws {
        routes = FakeRouteProvider()
        locations = FakeLocationProvider()
        opener = FakeTransitOpener()
        viewModel = MainViewModel(
            routeProvider: routes,
            locationProvider: locations,
            transitDirectionsOpener: opener
        )
        let viewModel: MainViewModel = viewModel
        observation = Task { await viewModel.observeLocation() }
        await assertEventually { self.locations.isObserved }
    }

    override func tearDown() async throws {
        observation?.cancel()
        for index in routes.calls.indices {
            routes.answer(index, with: .failure(RouteError.cancelled))
        }
    }

    private func assertEventually(
        _ condition: () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    private func fix(
        _ point: GeoPoint? = .home,
        authorization: LocationAuthorization = .authorized,
        reduced: Bool = false
    ) async {
        let snapshot = LocationSnapshot(authorization: authorization, isAccuracyReduced: reduced, location: point)
        locations.send(snapshot)
        await assertEventually { self.viewModel.location == snapshot }
    }

    private func requests(_ count: Int) async {
        await assertEventually { self.routes.calls.count == count }
    }

    private func route(_ mode: TravelMode = .walking, duration: Double = 60) -> TravelRoute {
        TravelRoute(mode: mode, geometry: mode == .transit ? [] : [.home, .work], duration: duration, distance: 1)
    }

    /// Answers a request and waits until the view model has processed it.
    private func answer(_ index: Int, _ result: Result<TravelRoute, any Error>) async {
        await assertEventually { self.routes.isPending(index) }
        routes.answer(index, with: result)
        await assertEventually { self.routes.returned.contains(index) }
    }

    private func applyCamera() {
        if let id = viewModel.cameraCommand?.id { viewModel.cameraCommandApplied(id) }
    }

    func testObserveLocation_requestsAuthorizationAndFollowsSnapshots() async {
        XCTAssertEqual(locations.authorizationRequests, 1)
        await fix(nil, authorization: .denied)
        XCTAssertTrue(viewModel.isLocationBlocked)
        await fix(nil, authorization: .restricted)
        XCTAssertTrue(viewModel.isLocationBlocked)
        await fix(.home)
        XCTAssertFalse(viewModel.isLocationBlocked)
    }

    func testDestinationBeforeFix_waitsThenRequestsExactlyOnce() async {
        viewModel.setDestination(.work)
        XCTAssertEqual(viewModel.routeState, .waitingForLocation)
        XCTAssertTrue(routes.calls.isEmpty)

        await fix(.home)
        await requests(1)
        XCTAssertEqual(viewModel.routeState, .loading)

        await fix(GeoPoint(latitude: 50.46, longitude: 30.53))
        // A following request shows that the later fix did not add one.
        viewModel.selectTravelMode(.driving)
        await requests(2)
        XCTAssertEqual(routes.calls.map(\.mode), [.walking, .driving])
        XCTAssertEqual(routes.calls[0], .init(origin: .home, destination: .work, mode: .walking))
    }

    func testLaterFix_afterRouteLoaded_doesNotRequestOrMoveCamera() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route()))
        applyCamera()

        await fix(.work)

        XCTAssertNil(viewModel.cameraCommand)
        XCTAssertEqual(viewModel.routeState, .loaded(route()))
        viewModel.retryRoute()
        await requests(2)
        XCTAssertEqual(routes.calls.count, 2)
        XCTAssertEqual(routes.calls[1].origin, .work)
    }

    func testModeChange_rebuildsAndSameModeDoesNot() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route()))

        viewModel.selectTravelMode(.walking)
        XCTAssertEqual(viewModel.routeState, .loaded(route()))
        viewModel.selectTravelMode(.driving)

        XCTAssertEqual(viewModel.routeState, .loading)
        XCTAssertTrue(viewModel.routeLine.isEmpty)
        await requests(2)
        XCTAssertEqual(routes.calls[1].mode, .driving)
    }

    func testStaleSuccess_neverOverwritesNewerResult() async {
        await fix()
        viewModel.setDestination(.work)
        await requests(1)
        viewModel.selectTravelMode(.driving)
        await requests(2)

        await answer(1, .success(route(.driving, duration: 2)))
        await answer(0, .success(route(.walking, duration: 1)))

        XCTAssertEqual(viewModel.routeState, .loaded(route(.driving, duration: 2)))
        XCTAssertTrue(routes.cancelled.contains(0))
    }

    func testStaleFailureFinishingFirst_leavesNewerRequestLoading() async {
        await fix()
        viewModel.setDestination(.work)
        await requests(1)
        viewModel.setDestination(.home)
        await requests(2)

        await answer(0, .failure(RouteError.network))
        XCTAssertEqual(viewModel.routeState, .loading)

        await answer(1, .success(route()))
        XCTAssertEqual(viewModel.routeState, .loaded(route()))
    }

    func testClearWhileLoading_staysIdleWhenResultArrives() async {
        await fix()
        viewModel.setDestination(.work)
        await requests(1)

        viewModel.clearDestination()
        XCTAssertEqual(viewModel.routeState, .idle)
        XCTAssertNil(viewModel.destination)
        applyCamera()

        await answer(0, .success(route()))

        XCTAssertEqual(viewModel.routeState, .idle)
        XCTAssertTrue(viewModel.routeLine.isEmpty)
        XCTAssertNil(viewModel.cameraCommand)
    }

    func testClearWhileWaiting_firstFixRequestsNothing() async {
        viewModel.setDestination(.work)
        viewModel.clearDestination()

        await fix()
        viewModel.setDestination(.work)

        await requests(1)
        XCTAssertEqual(routes.calls.count, 1)
    }

    func testFailureThenRetry() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .failure(RouteError.network))
        XCTAssertEqual(viewModel.routeState, .failed(.network))
        XCTAssertTrue(viewModel.routeLine.isEmpty)

        viewModel.retryRoute()
        XCTAssertEqual(viewModel.routeState, .loading)
        await answer(1, .success(route()))

        XCTAssertEqual(viewModel.routeState, .loaded(route()))
    }

    func testProviderErrors_mapForeignAndCancelled() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .failure(URLError(.timedOut)))
        XCTAssertEqual(viewModel.routeState, .failed(.network))

        viewModel.retryRoute()
        await answer(1, .failure(RouteError.cancelled))
        XCTAssertEqual(viewModel.routeState, .failed(.unknown))
    }

    private func transitRoute(legLines: [[GeoPoint]], departure: Date? = nil) -> TravelRoute {
        let legs = legLines.enumerated().map { index, line in
            TransitLeg(
                kind: index == 0 ? .walk : .bus, lineName: nil, headsign: nil, fromName: nil, toName: nil,
                departure: .distantPast, arrival: .distantPast, duration: 60,
                isRealTime: false, geometry: line
            )
        }
        return TravelRoute(
            mode: .transit, geometry: [.home, .work], duration: 5, distance: nil,
            legs: legs, departure: departure, arrival: departure
        )
    }

    func testTransit_withoutLegLines_drawsNothingAndDoesNotFit() async {
        await fix()
        viewModel.selectTravelMode(.transit)
        viewModel.setDestination(.work)
        applyCamera()

        let route = transitRoute(legLines: [[], [.home]])
        await answer(0, .success(route))

        XCTAssertEqual(viewModel.routeState, .loaded(route))
        XCTAssertTrue(viewModel.routeSegments.isEmpty)
        XCTAssertTrue(viewModel.routeLine.isEmpty)
        XCTAssertNil(viewModel.cameraCommand)
    }

    func testTransit_withLegLines_drawsSegmentsAndFitsThem() async {
        await fix()
        viewModel.selectTravelMode(.transit)
        viewModel.setDestination(.work)
        applyCamera()
        let middle = GeoPoint(latitude: 50, longitude: 27)

        await answer(0, .success(transitRoute(legLines: [[.home, middle], [middle, .work]])))

        XCTAssertEqual(viewModel.routeSegments.map(\.style), [.walk, .solid])
        XCTAssertEqual(viewModel.routeLine, [.home, middle, middle, .work])
        XCTAssertEqual(viewModel.cameraCommand?.target, .fit([.home, middle, middle, .work]))
    }

    func testNoRequestRepeatsWithoutUserAction() async {
        await fix()
        viewModel.selectTravelMode(.transit)
        viewModel.setDestination(.work)
        // A departure that has passed must not be refreshed on its own.
        await answer(0, .success(transitRoute(legLines: [[.home, .work]], departure: .distantPast)))
        await fix(.work)
        await fix(nil)
        await fix(.home, reduced: true)
        viewModel.selectTravelMode(.transit)
        viewModel.mapStyleLoaded()
        viewModel.prepareOfflineMaps()

        viewModel.retryRoute()
        await requests(2)
        await answer(1, .failure(RouteError.rateLimited))
        await fix(.work)
        await fix(.home)

        // The last user action shows that nothing was requested in between.
        viewModel.selectTravelMode(.walking)
        await requests(3)
        XCTAssertEqual(routes.calls.map(\.mode), [.transit, .transit, .walking])
    }

    func testSinglePointRoute_hasNoLine() async {
        await fix()
        viewModel.setDestination(.work)
        applyCamera()
        await answer(0, .success(TravelRoute(mode: .walking, geometry: [.home], duration: 1, distance: 0)))

        XCTAssertTrue(viewModel.routeLine.isEmpty)
        XCTAssertNil(viewModel.cameraCommand)
    }

    func testDeniedAuthorization_keepsWaitingWithoutRequest() async {
        await fix(nil, authorization: .denied)

        viewModel.setDestination(.work)
        viewModel.locateUser()

        XCTAssertEqual(viewModel.routeState, .waitingForLocation)
        XCTAssertTrue(viewModel.isLocationBlocked)
        XCTAssertTrue(viewModel.isLocationAlertPresented)
        XCTAssertNil(viewModel.cameraCommand)
        XCTAssertTrue(routes.calls.isEmpty)
    }

    func testLocateUser_dependsOnAuthorization() async {
        viewModel.locateUser()
        XCTAssertEqual(locations.authorizationRequests, 2)
        XCTAssertFalse(viewModel.isLocationAlertPresented)

        await fix()
        applyCamera()
        viewModel.locateUser()
        XCTAssertEqual(viewModel.cameraCommand?.target, .followUser)
    }

    func testInvalidDestination_isIgnored() {
        viewModel.setDestination(GeoPoint(latitude: .nan, longitude: 0))

        XCTAssertNil(viewModel.destination)
        XCTAssertEqual(viewModel.routeState, .idle)
    }

    func testFirstFix_centresOnce() async {
        await fix(.home)
        XCTAssertEqual(viewModel.cameraCommand?.target, .center(.home, zoom: 15))
        applyCamera()

        await fix(.work)

        XCTAssertNil(viewModel.cameraCommand)
    }

    func testFirstFix_withReducedAccuracy_zoomsOut() async {
        await fix(.home, reduced: true)

        XCTAssertEqual(viewModel.cameraCommand?.target, .center(.home, zoom: 11))
    }

    func testFirstFix_withDestination_doesNotCentre() async {
        viewModel.setDestination(.work)

        await fix()

        XCTAssertNil(viewModel.cameraCommand)
    }

    func testRoute_fitsOncePerRouteAndAcknowledgesById() async throws {
        await fix()
        let centre = try XCTUnwrap(viewModel.cameraCommand)
        viewModel.setDestination(.work)
        await answer(0, .success(route()))
        let fit = try XCTUnwrap(viewModel.cameraCommand)
        XCTAssertEqual(fit.target, .fit([.home, .work]))
        XCTAssertNotEqual(fit.id, centre.id)

        viewModel.cameraCommandApplied(centre.id)
        XCTAssertEqual(viewModel.cameraCommand, fit, "An old acknowledgement must not drop the new command")
        viewModel.cameraCommandApplied(fit.id)
        XCTAssertNil(viewModel.cameraCommand)

        await fix(.work)
        XCTAssertNil(viewModel.cameraCommand)

        viewModel.retryRoute()
        await answer(1, .success(route()))
        XCTAssertNotEqual(try XCTUnwrap(viewModel.cameraCommand).id, fit.id)
    }

    func testOpenInAppleMaps_usesDestinationOnlyWhenSet() {
        viewModel.openInAppleMaps()
        XCTAssertTrue(opener.destinations.isEmpty)

        viewModel.setDestination(.work)
        viewModel.openInAppleMaps()

        XCTAssertEqual(opener.destinations, [.work])
    }

    func testShowRegion_fitsBoundsOrDoesNothing() {
        viewModel.showRegion(.stub("none", bounds: nil))
        viewModel.showRegion(.stub("bad", bounds: .box(south: 60)))
        XCTAssertNil(viewModel.cameraCommand)

        viewModel.showRegion(.stub("ok"))

        let box = OfflineMapBounds.box()
        XCTAssertEqual(viewModel.cameraCommand?.target, .fit([box.southWest, box.northEast]))
    }

    func testPrepareOfflineMaps_offersVisibleAreaAndKeepsSameViewModel() {
        let offline = viewModel.offlineMaps
        viewModel.visibleBoundsChanged(.box())
        XCTAssertNil(offline.selectedBounds)

        viewModel.prepareOfflineMaps()

        XCTAssertEqual(offline.selectedBounds, .box())
        XCTAssertTrue(viewModel.offlineMaps === offline)
    }

    func testDeinit_cancelsRunningRequest() async {
        await fix()
        viewModel.setDestination(.work)
        await requests(1)
        observation?.cancel()
        await observation?.value
        observation = nil
        weak let released = viewModel

        viewModel = nil

        await assertEventually { released == nil }
        await answer(0, .success(route()))
        XCTAssertTrue(routes.cancelled.contains(0))
    }

    func testUserMovedMap_beforeFirstFix_preventsCentring() async {
        viewModel.userMovedMap()

        await fix()

        XCTAssertNil(viewModel.cameraCommand)
    }

    func testShowRegion_beforeFirstFix_keepsRegionOnScreen() async {
        viewModel.showRegion(.stub("ok"))
        applyCamera()

        await fix()

        XCTAssertNil(viewModel.cameraCommand)
    }

    func testShowRegion_withoutUsableBounds_stillCentresOnFirstFix() async {
        viewModel.showRegion(.stub("none", bounds: nil))

        await fix()

        XCTAssertEqual(viewModel.cameraCommand?.target, .center(.home, zoom: 15))
    }

    func testLocateUser_beforeFirstFix_keepsFollowing() async {
        await fix(nil)
        viewModel.locateUser()
        applyCamera()

        await fix()

        XCTAssertNil(viewModel.cameraCommand)
    }

    func testSetDestinationAtMapCentre_withoutCentre_doesNothing() {
        viewModel.setDestinationAtMapCentre()

        XCTAssertNil(viewModel.destination)
        XCTAssertEqual(viewModel.routeState, .idle)
    }

    func testSetDestinationAtMapCentre_usesLatestCentreAndRequestsRoute() async {
        await fix()
        viewModel.mapCentreChanged(.home)
        viewModel.mapCentreChanged(.work)
        XCTAssertNil(viewModel.destination, "Moving the map alone chooses nothing")

        viewModel.setDestinationAtMapCentre()

        XCTAssertEqual(viewModel.destination, .work)
        await requests(1)
        XCTAssertEqual(routes.calls[0].destination, .work)
    }

    func testSetDestinationAtMapCentre_withInvalidCentre_isIgnored() {
        viewModel.mapCentreChanged(GeoPoint(latitude: 0, longitude: 200))

        viewModel.setDestinationAtMapCentre()

        XCTAssertNil(viewModel.destination)
    }

    func testMapLoadingFailure_isShownUntilStyleLoads() {
        XCTAssertFalse(viewModel.hasMapLoadingFailed)
        viewModel.mapLoadingFailed()
        XCTAssertTrue(viewModel.hasMapLoadingFailed)
        viewModel.mapStyleLoaded()
        XCTAssertFalse(viewModel.hasMapLoadingFailed)
    }

    func testTemporaryLocationLoss_keepsLoadedRoute() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route()))

        await fix(nil)

        XCTAssertEqual(viewModel.routeState, .loaded(route()))
        XCTAssertEqual(viewModel.routeLine, [.home, .work])
    }

    func testModeChangeDuringLocationGap_waitsForFix() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route()))
        await fix(nil)

        viewModel.selectTravelMode(.driving)

        XCTAssertEqual(viewModel.routeState, .waitingForLocation)
        XCTAssertTrue(viewModel.routeLine.isEmpty)
        XCTAssertEqual(routes.calls.count, 1)

        await fix(.work)
        await requests(2)
        XCTAssertEqual(routes.calls[1], .init(origin: .work, destination: .work, mode: .driving))
    }

    // MARK: - Showing the whole route

    func testCanShowRoute_isFalseWithoutALoadedRoute() async {
        XCTAssertFalse(viewModel.canShowRoute, "idle")
        viewModel.setDestination(.work)
        XCTAssertEqual(viewModel.routeState, .waitingForLocation)
        XCTAssertFalse(viewModel.canShowRoute, "waiting")
        await fix()
        XCTAssertEqual(viewModel.routeState, .loading)
        XCTAssertFalse(viewModel.canShowRoute, "loading")

        await answer(0, .failure(RouteError.network))

        XCTAssertEqual(viewModel.routeState, .failed(.network))
        XCTAssertFalse(viewModel.canShowRoute, "failed")
    }

    func testCanShowRoute_followsTheLiveRoute() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route()))
        XCTAssertTrue(viewModel.canShowRoute)

        viewModel.selectTravelMode(.driving)
        XCTAssertFalse(viewModel.canShowRoute, "A mode change is loading")
        await answer(1, .success(route(.driving)))
        XCTAssertTrue(viewModel.canShowRoute)

        viewModel.clearDestination()
        XCTAssertFalse(viewModel.canShowRoute, "cleared")
    }

    func testRouteWithoutALine_cannotBeShown() async {
        await fix()
        applyCamera()
        viewModel.setDestination(.work)
        await answer(0, .success(TravelRoute(mode: .walking, geometry: [.home], duration: 1, distance: 0)))

        XCTAssertFalse(viewModel.canShowRoute)
        viewModel.showRoute()
        XCTAssertNil(viewModel.cameraCommand)
    }

    func testShowRoute_sendsANewFitEachTimeWithoutRequest() async throws {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route()))
        let first = try XCTUnwrap(viewModel.cameraCommand)

        viewModel.showRoute()
        let second = try XCTUnwrap(viewModel.cameraCommand)
        XCTAssertEqual(second.target, .fit(viewModel.routeLine))
        XCTAssertNotEqual(second.id, first.id)

        viewModel.cameraCommandApplied(second.id)
        XCTAssertNil(viewModel.cameraCommand)
        viewModel.showRoute()
        let third = try XCTUnwrap(viewModel.cameraCommand)
        XCTAssertEqual(third.target, .fit([.home, .work]))
        XCTAssertNotEqual(third.id, second.id)

        XCTAssertEqual(viewModel.routeState, .loaded(route()))
        XCTAssertEqual(routes.calls.count, 1)
    }

    func testLocateUserAndShowRoute_replaceEachOther() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route()))

        viewModel.showRoute()
        viewModel.locateUser()
        XCTAssertEqual(viewModel.cameraCommand?.target, .followUser)
        viewModel.showRoute()
        XCTAssertEqual(viewModel.cameraCommand?.target, .fit([.home, .work]))
        viewModel.locateUser()
        XCTAssertEqual(viewModel.cameraCommand?.target, .followUser)
    }

    func testInitWithServices_passesKeepAliveAndProviderToOfflineMaps() {
        let keepAlive = FakeDownloadKeepAlive()
        let offline = FakeOfflineMapProvider()
        let viewModel = MainViewModel(services: MainScreenServices(
            offlineMapProvider: offline,
            downloadKeepAlive: keepAlive
        ))
        viewModel.visibleBoundsChanged(.box())
        viewModel.prepareOfflineMaps()

        viewModel.offlineMaps.download()

        XCTAssertEqual(keepAlive.begins, 1)
        viewModel.offlineMaps.cancelDownload()
        XCTAssertEqual(keepAlive.ends, 1)
    }

    func testPrepareOfflineMaps_clearsUnseenFailure() async {
        let offline = FakeOfflineMapProvider()
        let viewModel = MainViewModel(offlineMapProvider: offline)
        viewModel.offlineMaps.select(.box())
        viewModel.offlineMaps.download()
        await assertEventually { offline.downloads.count == 1 }
        offline.downloads[0].continuation.finish(throwing: OfflineMapError.network)
        await assertEventually { viewModel.offlineMaps.hasUnseenDownloadFailure }

        viewModel.prepareOfflineMaps()

        XCTAssertFalse(viewModel.offlineMaps.hasUnseenDownloadFailure)
        XCTAssertEqual(viewModel.offlineMaps.errorMessage, OfflineMapError.network.message)
    }

    // MARK: Location timeout

    private let timeout = Duration.milliseconds(50)

    /// Replaces the fixture with one that gives up on a fix quickly.
    private func useShortTimeout() async {
        observation?.cancel()
        await observation?.value
        locations = FakeLocationProvider()
        viewModel = MainViewModel(
            routeProvider: routes,
            locationProvider: locations,
            locationTimeout: timeout
        )
        let viewModel: MainViewModel = viewModel
        observation = Task { await viewModel.observeLocation() }
        await assertEventually { self.locations.isObserved }
    }

    /// Returns once a longer wait, started now, has expired. Any timer of the
    /// fixture that is still running has then expired too.
    private func waitPastTimeout() async {
        let provider = FakeLocationProvider()
        let control = MainViewModel(locationProvider: provider, locationTimeout: timeout * 3)
        let task = Task { await control.observeLocation() }
        defer { task.cancel() }
        await assertEventually { provider.isObserved }
        control.setDestination(.work)
        provider.send(LocationSnapshot(authorization: .authorized))
        await assertEventually { control.isLocationUnavailable }
    }

    private func waitForUnavailable() async {
        await assertEventually { self.viewModel.isLocationUnavailable }
    }

    func testTimeout_whileAuthorizedAndWaiting_marksLocationUnavailable() async {
        await useShortTimeout()
        await fix(nil)
        viewModel.setDestination(.work)
        XCTAssertFalse(viewModel.isLocationUnavailable)

        await waitForUnavailable()

        XCTAssertEqual(viewModel.routeState, .waitingForLocation)
        XCTAssertTrue(routes.calls.isEmpty)
    }

    func testTimeout_startsWhenAccessIsGrantedWhileWaiting() async {
        await useShortTimeout()
        viewModel.setDestination(.work)
        await waitPastTimeout()
        XCTAssertFalse(viewModel.isLocationUnavailable, "Access is not answered yet")

        await fix(nil)

        await waitForUnavailable()
    }

    func testTimeout_withoutAccess_neverFires() async {
        await useShortTimeout()
        await fix(nil, authorization: .denied)
        viewModel.setDestination(.work)

        await waitPastTimeout()

        XCTAssertFalse(viewModel.isLocationUnavailable)
        XCTAssertEqual(viewModel.routeState, .waitingForLocation)
    }

    func testTimeout_withoutWaitingRoute_neverFires() async {
        await useShortTimeout()
        await fix(nil)

        await waitPastTimeout()

        XCTAssertFalse(viewModel.isLocationUnavailable)
    }

    func testFixAfterTimeout_clearsFlagAndRequestsExactlyOneRoute() async {
        await useShortTimeout()
        await fix(nil)
        viewModel.setDestination(.work)
        await waitForUnavailable()

        await fix(.home)

        XCTAssertFalse(viewModel.isLocationUnavailable)
        XCTAssertEqual(viewModel.routeState, .loading)
        await requests(1)
        await fix(.work)
        viewModel.selectTravelMode(.driving)
        await requests(2)
        XCTAssertEqual(routes.calls.map(\.mode), [.walking, .driving])
        await waitPastTimeout()
        XCTAssertFalse(viewModel.isLocationUnavailable)
    }

    func testClearingDestinationBeforeTimeout_stopsTheWait() async {
        await useShortTimeout()
        await fix(nil)
        viewModel.setDestination(.work)

        viewModel.clearDestination()
        await waitPastTimeout()

        XCTAssertFalse(viewModel.isLocationUnavailable)
        XCTAssertEqual(viewModel.routeState, .idle)
    }

    func testLosingAccess_beforeTimeout_stopsTheWait() async {
        await useShortTimeout()
        await fix(nil)
        viewModel.setDestination(.work)

        await fix(nil, authorization: .denied)
        await waitPastTimeout()

        XCTAssertFalse(viewModel.isLocationUnavailable)
    }

    func testLosingAccess_afterTimeout_clearsFlag() async {
        await useShortTimeout()
        await fix(nil)
        viewModel.setDestination(.work)
        await waitForUnavailable()

        await fix(nil, authorization: .restricted)

        XCTAssertFalse(viewModel.isLocationUnavailable)
    }

    func testRetryAfterTimeout_restartsTheWait() async {
        await useShortTimeout()
        await fix(nil)
        viewModel.setDestination(.work)
        await waitForUnavailable()

        viewModel.retryRoute()

        XCTAssertFalse(viewModel.isLocationUnavailable)
        XCTAssertEqual(viewModel.routeState, .waitingForLocation)
        await waitForUnavailable()
        XCTAssertTrue(routes.calls.isEmpty)
    }

    func testEndingObservation_stopsTheWaitTimer() async {
        await useShortTimeout()
        await fix(nil)
        viewModel.setDestination(.work)

        observation?.cancel()
        await observation?.value
        await waitPastTimeout()

        XCTAssertFalse(viewModel.isLocationUnavailable)
        XCTAssertEqual(viewModel.routeState, .waitingForLocation)
    }

    func testEndingObservation_afterTimeout_clearsFlag() async {
        await useShortTimeout()
        await fix(nil)
        viewModel.setDestination(.work)
        await waitForUnavailable()

        observation?.cancel()
        await observation?.value

        XCTAssertFalse(viewModel.isLocationUnavailable)
    }

    // MARK: Map loading

    func testSourceFailures_needEverySourceToRecover() {
        viewModel.mapLoadingFailed(sourceID: "a")
        viewModel.mapLoadingFailed(sourceID: "b")
        viewModel.mapLoadingFailed(sourceID: "a")

        viewModel.mapSourceLoaded("other")
        viewModel.mapSourceLoaded("a")
        XCTAssertTrue(viewModel.hasMapLoadingFailed)
        viewModel.mapSourceLoaded("b")
        XCTAssertFalse(viewModel.hasMapLoadingFailed)
    }

    func testSourceLoad_doesNotClearStyleFailure() {
        viewModel.mapLoadingFailed()
        viewModel.mapLoadingFailed(sourceID: "a")

        viewModel.mapSourceLoaded("a")

        XCTAssertTrue(viewModel.hasMapLoadingFailed)
        viewModel.mapStyleLoaded()
        XCTAssertFalse(viewModel.hasMapLoadingFailed)
    }

    func testStyleLoad_clearsAllFailures() {
        viewModel.mapLoadingFailed()
        viewModel.mapLoadingFailed(sourceID: "a")
        viewModel.mapStyleLoaded()
        XCTAssertFalse(viewModel.hasMapLoadingFailed)

        // A forgotten source must not keep a later failure on screen.
        viewModel.mapLoadingFailed(sourceID: "b")
        viewModel.mapSourceLoaded("b")
        XCTAssertFalse(viewModel.hasMapLoadingFailed)
    }

    func testSourceLoad_withoutFailure_changesNothing() {
        viewModel.mapSourceLoaded("a")

        XCTAssertFalse(viewModel.hasMapLoadingFailed)
    }
}
