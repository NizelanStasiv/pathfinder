import XCTest
@testable import Pathfinder

/// Saving routes to the history and asking for location access.
@MainActor
final class MainViewModelHistoryTests: XCTestCase {

    private var routes: FakeRouteProvider!
    private var locations: FakeLocationProvider!
    private var store: FakeRouteHistoryStore!
    private var userID: String?
    private var limit: Int?
    private var limitRequests: [String] = []
    private var viewModel: MainViewModel!
    private var observation: Task<Void, Never>?

    override func setUp() async throws {
        routes = FakeRouteProvider()
        locations = FakeLocationProvider()
        store = FakeRouteHistoryStore()
        userID = "user-1"
        limit = PremiumStatus.freeHistoryLimit
        limitRequests = []
        viewModel = MainViewModel(
            routeProvider: routes,
            locationProvider: locations,
            routeHistoryStore: store,
            currentUserID: { [unowned self] in self.userID },
            historyLimit: { [unowned self] userID in
                self.limitRequests.append(userID)
                return self.limit
            }
        )
        let viewModel: MainViewModel = viewModel
        observation = Task { await viewModel.observeLocation() }
        await wait { self.locations.isObserved }
    }

    override func tearDown() async throws {
        observation?.cancel()
        for index in routes.calls.indices {
            routes.answer(index, with: .failure(RouteError.cancelled))
        }
        for _ in store.saves { store.releaseSave() }
    }

    private func wait(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    private func fix(_ point: GeoPoint? = .home, authorization: LocationAuthorization = .authorized) async {
        let snapshot = LocationSnapshot(authorization: authorization, location: point)
        locations.send(snapshot)
        // A repeated snapshot changes nothing, so give it time to be applied.
        if viewModel.location == snapshot {
            try? await Task.sleep(for: .milliseconds(50))
        }
        await wait { self.viewModel.location == snapshot }
    }

    private func route(_ duration: Double = 60) -> TravelRoute {
        TravelRoute(mode: .walking, geometry: [.home, .work], duration: duration, distance: 1)
    }

    private func answer(_ index: Int, _ result: Result<TravelRoute, any Error>) async {
        await wait { self.routes.isPending(index) }
        routes.answer(index, with: result)
        await wait { self.routes.returned.contains(index) }
    }

    private func saved(_ count: Int, file: StaticString = #filePath, line: UInt = #line) async {
        await wait({ self.store.saves.count == count }, file: file, line: line)
    }

    // MARK: - History

    func testSignedIn_savesTheLoadedRoute() async {
        await fix()
        viewModel.setDestination(.work)

        await answer(0, .success(route()))

        await saved(1)
        XCTAssertEqual(store.saves.first?.route, route())
        XCTAssertEqual(store.saves.first?.destination, .work)
        XCTAssertEqual(store.saves.first?.userID, "user-1")
    }

    func testGuest_savesNothing_andUserIsReadAtSaveTime() async {
        userID = nil
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route(1)))
        await wait { self.viewModel.routeState == .loaded(self.route(1)) }

        userID = "user-2"
        viewModel.retryRoute()
        await answer(1, .success(route(2)))

        await saved(1)
        XCTAssertEqual(store.saves.map(\.route), [route(2)])
        XCTAssertEqual(store.saves.map(\.userID), ["user-2"])
    }

    func testRouteFailureAndStaleResult_areNotSaved() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .failure(RouteError.network))
        await wait { self.viewModel.routeState == .failed(.network) }

        viewModel.retryRoute()
        await wait { self.routes.isPending(1) }
        viewModel.retryRoute()
        await answer(2, .success(route(3)))
        await answer(1, .success(route(2)))

        await saved(1)
        XCTAssertEqual(store.saves.map(\.route), [route(3)])
    }

    func testID_isKeptAcrossModeChangeAndRetry_andNewPerDestination() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route(1)))
        viewModel.selectTravelMode(.driving)
        await answer(1, .success(route(2)))
        viewModel.retryRoute()
        await answer(2, .success(route(3)))
        // The same place chosen again is a new journey.
        viewModel.setDestination(.work)
        await answer(3, .success(route(4)))
        viewModel.clearDestination()
        viewModel.setDestination(.home)
        await answer(4, .success(route(5)))

        await saved(5)
        let ids = store.saves.map(\.id)
        XCTAssertEqual(Set(ids.prefix(3)).count, 1)
        XCTAssertEqual(Set(ids).count, 3)
    }

    func testSlowStore_savesInOrderAndDoesNotDelayRoutes() async {
        store.holdsSaves = true
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route(1)))
        await saved(1)

        viewModel.selectTravelMode(.driving)
        await answer(1, .success(route(2)))
        await wait { self.viewModel.routeState == .loaded(self.route(2)) }
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(store.saves.count, 1, "The second save must wait for the first")

        store.releaseSave()

        await saved(2)
        XCTAssertEqual(store.saves.map(\.route), [route(1), route(2)])
        XCTAssertEqual(store.finishedSaves, 1)
        store.releaseSave()
        await wait { self.store.finishedSaves == 2 }
    }

    func testStoreError_doesNotAffectTheRouteOrLaterSaves() async {
        store.saveError = CocoaError(.fileWriteOutOfSpace)
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route(1)))
        await wait { self.store.finishedSaves == 1 }

        XCTAssertEqual(viewModel.routeState, .loaded(route(1)))
        XCTAssertFalse(viewModel.isLocationAlertPresented)

        viewModel.retryRoute()
        await answer(1, .success(route(2)))
        await saved(2)
    }

    // MARK: - Saved paths

    private func savedEntry(mode: TravelMode = .driving) -> RouteHistoryEntry {
        .stub(1, mode: mode)
    }

    func testShowSavedRoute_showsItWithoutRequestOrSave() async {
        await fix()
        let entry = savedEntry()

        viewModel.showSavedRoute(entry)
        try? await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(viewModel.routeState, .loaded(entry.route))
        XCTAssertEqual(viewModel.destination, entry.destination)
        XCTAssertEqual(viewModel.travelMode, .driving)
        XCTAssertEqual(viewModel.savedPathDate, entry.savedAt)
        XCTAssertEqual(viewModel.cameraCommand?.target, .fit(viewModel.routeLine))
        XCTAssertFalse(viewModel.routeLine.isEmpty)
        XCTAssertEqual(routes.calls.count, 0)
        XCTAssertEqual(store.saves.count, 0)
    }

    func testShowSavedRoute_beforeAFix_isNotReplacedOrMovedByIt() async {
        let entry = savedEntry()
        viewModel.showSavedRoute(entry)
        let command = viewModel.cameraCommand

        await fix()

        XCTAssertEqual(viewModel.routeState, .loaded(entry.route))
        XCTAssertEqual(viewModel.cameraCommand, command)
        XCTAssertEqual(routes.calls.count, 0)
    }

    func testShowSavedRoute_cancelsTheRunningRequest() async {
        await fix()
        viewModel.setDestination(.home)
        await wait { self.routes.isPending(0) }
        let entry = savedEntry()

        viewModel.showSavedRoute(entry)
        await answer(0, .success(route(9)))
        try? await Task.sleep(for: .milliseconds(50))

        XCTAssertTrue(routes.cancelled.contains(0))
        XCTAssertEqual(viewModel.routeState, .loaded(entry.route))
        XCTAssertEqual(store.saves.count, 0)
    }

    func testAfterSavedRoute_modeChangeAndRetry_requestAndSaveUnderANewID() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .success(route(1)))
        await saved(1)
        viewModel.showSavedRoute(savedEntry(mode: .walking))

        viewModel.selectTravelMode(.driving)
        XCTAssertNil(viewModel.savedPathDate)
        await answer(1, .success(route(2)))
        viewModel.retryRoute()
        await answer(2, .success(route(3)))

        await saved(3)
        XCTAssertNotEqual(store.saves[1].id, store.saves[0].id)
        XCTAssertNotEqual(store.saves[1].id, savedEntry().id)
        XCTAssertEqual(store.saves[2].id, store.saves[1].id)
        XCTAssertEqual(store.saves[1].destination, savedEntry().destination)
    }

    /// "Find current departures" asks again for the same place and mode.
    func testRetryOfASavedRoute_requestsAndDropsTheSavedDate() async {
        await fix()
        viewModel.showSavedRoute(savedEntry(mode: .transit))

        viewModel.retryRoute()

        XCTAssertNil(viewModel.savedPathDate)
        XCTAssertEqual(viewModel.routeState, .loading)
        await wait { self.routes.isPending(0) }
        XCTAssertEqual(routes.calls.first, .init(origin: .home, destination: .work, mode: .transit))
    }

    func testClearSavedRoute_forTheOwner_keepsIt() async {
        await fix()
        viewModel.showSavedRoute(savedEntry())

        viewModel.clearSavedRouteOfPreviousUser()

        XCTAssertNotNil(viewModel.savedPathDate)
        XCTAssertNotNil(viewModel.destination)
    }

    func testClearSavedRoute_afterSignOutOrAnotherUser_removesIt() async {
        await fix()
        for next in [nil, "user-2"] {
            userID = "user-1"
            viewModel.showSavedRoute(savedEntry())
            userID = next

            viewModel.clearSavedRouteOfPreviousUser()

            XCTAssertNil(viewModel.savedPathDate, "\(String(describing: next))")
            XCTAssertNil(viewModel.destination)
            XCTAssertEqual(viewModel.routeState, .idle)
            XCTAssertEqual(viewModel.routeSegments, [])
        }
        XCTAssertEqual(routes.calls.count, 0)
    }

    func testClearSavedRoute_leavesARouteThatIsNotFromHistory() async {
        await fix()
        viewModel.showSavedRoute(savedEntry())
        viewModel.setDestination(.work)
        userID = nil

        viewModel.clearSavedRouteOfPreviousUser()

        XCTAssertEqual(viewModel.destination, .work)
        XCTAssertEqual(viewModel.routeState, .loading)
    }

    func testShowRoute_onASavedRoute_fitsAgainWithoutRequestOrSave() async throws {
        await fix()
        viewModel.showSavedRoute(savedEntry())
        XCTAssertTrue(viewModel.canShowRoute)
        let first = try XCTUnwrap(viewModel.cameraCommand)
        viewModel.cameraCommandApplied(first.id)

        viewModel.showRoute()
        try? await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(viewModel.cameraCommand?.target, .fit(viewModel.routeLine))
        XCTAssertNotEqual(viewModel.cameraCommand?.id, first.id)
        XCTAssertNotNil(viewModel.savedPathDate)
        XCTAssertEqual(routes.calls.count, 0)
        XCTAssertEqual(store.saves.count, 0)

        viewModel.clearDestination()
        XCTAssertFalse(viewModel.canShowRoute)
    }

    func testSavedRouteWithoutALine_cannotBeShown() {
        let entry = RouteHistoryEntry(
            id: UUID(),
            savedAt: .now,
            destination: .work,
            route: TravelRoute(mode: .walking, geometry: [.home], duration: 1, distance: 0)
        )

        viewModel.showSavedRoute(entry)
        viewModel.showRoute()

        XCTAssertEqual(viewModel.routeState, .loaded(entry.route))
        XCTAssertFalse(viewModel.canShowRoute)
        XCTAssertNil(viewModel.cameraCommand)
    }

    // MARK: - History limit

    func testSavedRoute_isTrimmedToTheLimitKeepingItsID() async {
        await fix()
        viewModel.setDestination(.work)

        await answer(0, .success(route()))

        await wait { self.store.trims.count == 1 }
        XCTAssertEqual(limitRequests, ["user-1"])
        XCTAssertEqual(
            store.trims,
            [.init(limit: PremiumStatus.freeHistoryLimit, id: store.saves[0].id, userID: "user-1")]
        )
    }

    func testGuest_neverAsksForALimit() async {
        userID = nil
        await fix()
        viewModel.setDestination(.work)

        await answer(0, .success(route()))
        await wait { self.viewModel.routeState == .loaded(self.route()) }
        try? await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(limitRequests, [])
        XCTAssertEqual(store.trims, [])
    }

    func testShowingASavedPath_neverAsksForALimitOrTrims() async {
        await fix()

        viewModel.showSavedRoute(.stub(1))
        try? await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(limitRequests, [])
        XCTAssertEqual(store.trims, [])
    }

    // MARK: - Location access

    func testOpenWithoutAccess_alertsOnlyOnce() async {
        for authorization in [LocationAuthorization.denied, .restricted] {
            let provider = FakeLocationProvider()
            let viewModel = MainViewModel(locationProvider: provider)
            let task = Task { await viewModel.observeLocation() }
            defer { task.cancel() }
            await wait { provider.isObserved }

            provider.send(LocationSnapshot(authorization: authorization))
            await wait { viewModel.isLocationAlertPresented }

            viewModel.isLocationAlertPresented = false
            provider.send(LocationSnapshot(authorization: authorization, isAccuracyReduced: true))
            await wait { viewModel.location.isAccuracyReduced }
            XCTAssertFalse(viewModel.isLocationAlertPresented, "\(authorization)")
        }
    }

    func testRefusingThePromptInThisSession_doesNotAlert() async {
        await fix(nil, authorization: .notDetermined)

        await fix(nil, authorization: .denied)

        XCTAssertFalse(viewModel.isLocationAlertPresented)
    }

    func testChoosingDestination_whenBlocked_alertsEveryTime() async {
        await fix(nil, authorization: .notDetermined)
        for authorization in [LocationAuthorization.denied, .restricted] {
            await fix(nil, authorization: authorization)
            viewModel.isLocationAlertPresented = false

            viewModel.setDestination(.work)

            XCTAssertTrue(viewModel.isLocationAlertPresented, "\(authorization)")
        }
        XCTAssertEqual(locations.authorizationRequests, 1)
    }

    func testChoosingDestination_beforeAnswer_prompts() async {
        await fix(nil, authorization: .notDetermined)
        XCTAssertEqual(locations.authorizationRequests, 1)

        viewModel.setDestination(.work)

        XCTAssertEqual(locations.authorizationRequests, 2)
        XCTAssertFalse(viewModel.isLocationAlertPresented)
        XCTAssertEqual(viewModel.routeState, .waitingForLocation)
    }

    func testChoosingDestination_whenAuthorized_neitherPromptsNorAlerts() async {
        await fix()

        viewModel.setDestination(.work)

        XCTAssertEqual(locations.authorizationRequests, 1)
        XCTAssertFalse(viewModel.isLocationAlertPresented)
    }

    func testGrantingAccess_closesAlertAndBuildsTheWaitingRoute() async {
        await fix(nil, authorization: .denied)
        viewModel.setDestination(.work)
        XCTAssertTrue(viewModel.isLocationAlertPresented)

        await fix(.home)

        XCTAssertFalse(viewModel.isLocationAlertPresented)
        await wait { self.routes.calls.count == 1 }
        XCTAssertEqual(routes.calls.first, .init(origin: .home, destination: .work, mode: .walking))
    }
}
