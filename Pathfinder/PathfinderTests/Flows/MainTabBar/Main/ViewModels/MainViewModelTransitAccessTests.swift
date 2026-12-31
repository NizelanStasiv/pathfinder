import XCTest
@testable import Pathfinder

/// Public transport without worldwide access. `.home` is in Kyiv, `.work` in Lviv.
@MainActor
final class MainViewModelTransitAccessTests: XCTestCase {

    private var routes: FakeRouteProvider!
    private var locations: FakeLocationProvider!
    private var store: FakeRouteHistoryStore!
    private var isWorldwide = false
    private var viewModel: MainViewModel!
    private var observation: Task<Void, Never>?

    private let kyiv = GeoPoint(latitude: 50.4019, longitude: 30.4519)

    override func setUp() async throws {
        routes = FakeRouteProvider()
        locations = FakeLocationProvider()
        store = FakeRouteHistoryStore()
        isWorldwide = false
        viewModel = MainViewModel(
            routeProvider: routes,
            locationProvider: locations,
            routeHistoryStore: store,
            currentUserID: { "user-1" },
            hasWorldwideTransit: { [unowned self] in self.isWorldwide }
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
    }

    private func wait(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    private func fix(_ point: GeoPoint = .home, isReduced: Bool = false) async {
        let snapshot = LocationSnapshot(authorization: .authorized, isAccuracyReduced: isReduced, location: point)
        locations.send(snapshot)
        await wait { self.viewModel.location == snapshot }
    }

    private func route(_ mode: TravelMode) -> TravelRoute {
        TravelRoute(mode: mode, geometry: [.home, .work], duration: 60, distance: 1)
    }

    private func answer(_ index: Int, _ mode: TravelMode) async {
        await wait { self.routes.isPending(index) }
        routes.answer(index, with: .success(route(mode)))
        await wait { self.routes.returned.contains(index) }
    }

    /// Long enough for a request or a save that should not happen.
    private func settle() async {
        try? await Task.sleep(for: .milliseconds(100))
    }

    private func lockTransit() async {
        await fix()
        viewModel.selectTravelMode(.transit)
        viewModel.setDestination(.work)
        XCTAssertEqual(viewModel.routeState, .transitLocked)
    }

    /// From Lviv to Kyiv: locked until the user's location is in Kyiv too.
    private func lockTripIntoKyiv() async {
        await fix(.work)
        viewModel.selectTravelMode(.transit)
        viewModel.setDestination(kyiv)
        XCTAssertEqual(viewModel.routeState, .transitLocked)
    }

    func testLockedTrip_isRequestedOnceWhenAFixMakesItFree() async {
        for isReduced in [false, true] {
            viewModel.clearDestination()
            await lockTripIntoKyiv()
            let before = routes.calls.count

            await fix(.home, isReduced: isReduced)

            XCTAssertEqual(viewModel.routeState, .loading, "reduced: \(isReduced)")
            await wait { self.routes.calls.count == before + 1 }
            XCTAssertEqual(routes.calls.last, .init(origin: .home, destination: kyiv, mode: .transit))
            // Another free fix while the route loads.
            await fix(FreeTransitCity.kyiv.centre, isReduced: isReduced)
            await settle()
            XCTAssertEqual(routes.calls.count, before + 1, "reduced: \(isReduced)")
        }
    }

    func testLockedTrip_aFixThatKeepsItLocked_changesNothing() async {
        await lockTripIntoKyiv()

        await fix(GeoPoint(latitude: 49.85, longitude: 24.02))
        await fix(FreeTransitCity.newYork.centre, isReduced: true)
        await settle()

        XCTAssertEqual(viewModel.routeState, .transitLocked)
        XCTAssertEqual(routes.calls, [])
    }

    func testLaterFixes_doNotRequestAgainAfterARouteOrAFailure() async {
        let results: [Result<TravelRoute, any Error>] = [
            .success(route(.transit)), .failure(RouteError.network)
        ]
        viewModel.selectTravelMode(.transit)
        for (index, result) in results.enumerated() {
            await fix(.home)
            viewModel.setDestination(kyiv)
            await wait { self.routes.isPending(index) }
            routes.answer(index, with: result)
            await wait { self.viewModel.routeState != .loading }
            let state = viewModel.routeState

            await fix(FreeTransitCity.kyiv.centre)
            await fix(.work)
            await settle()

            XCTAssertEqual(viewModel.routeState, state)
            XCTAssertEqual(routes.calls.count, index + 1)
        }
    }

    /// A saved transit path into Lviv, which a free user could not request now.
    func testSavedTransitPathOutsideTheFreeCities_staysLoadedWithoutAccess() async {
        let entry = RouteHistoryEntry.stub(1, mode: .transit)
        viewModel.showSavedRoute(entry)

        await fix()
        await fix(kyiv)
        viewModel.transitAccessChanged()
        isWorldwide = true
        viewModel.transitAccessChanged()
        await settle()

        XCTAssertEqual(viewModel.routeState, .loaded(entry.route))
        XCTAssertEqual(viewModel.savedPathDate, entry.savedAt)
        XCTAssertEqual(routes.calls, [])
    }

    func testRetryOfASavedPathWithoutAccess_locksAndDropsTheSavedDateAndSaving() async {
        store.enabledUsers = []
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .walking)
        await wait { self.viewModel.saving.isOfferVisible && self.store.saves.count == 1 }
        viewModel.showSavedRoute(.stub(1, mode: .transit))
        let saves = store.saves.count

        viewModel.retryRoute()
        await settle()

        XCTAssertEqual(viewModel.routeState, .transitLocked)
        XCTAssertNil(viewModel.savedPathDate)
        XCTAssertFalse(viewModel.saving.isOfferVisible)
        XCTAssertFalse(viewModel.saving.hasFailed)
        XCTAssertEqual(store.saves.count, saves)
        XCTAssertEqual(routes.calls.count, 1)
    }

    func testLocking_hidesTheSaveOfferOfTheLiveRoute() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .walking)
        await wait { self.viewModel.saving.isOfferVisible }

        viewModel.selectTravelMode(.transit)

        XCTAssertEqual(viewModel.routeState, .transitLocked)
        XCTAssertFalse(viewModel.saving.isOfferVisible)
    }

    func testDefault_isUnlocked() {
        XCTAssertTrue(MainViewModel().isWorldwideTransitUnlocked)
    }

    func testIsWorldwideTransitUnlocked_followsTheClosure() {
        XCTAssertFalse(viewModel.isWorldwideTransitUnlocked)
        isWorldwide = true
        XCTAssertTrue(viewModel.isWorldwideTransitUnlocked)
    }

    func testLockedTrip_sendsNoRequestAndSavesNothing() async {
        await lockTransit()
        await settle()

        XCTAssertEqual(routes.calls, [])
        XCTAssertEqual(store.saves, [])
        XCTAssertEqual(viewModel.routeSegments, [])
    }

    func testOriginOutsideTheFreeCities_isLockedEvenWithDestinationInside() async {
        await fix(.work)
        viewModel.selectTravelMode(.transit)

        viewModel.setDestination(kyiv)

        XCTAssertEqual(viewModel.routeState, .transitLocked)
    }

    func testTripInsideAFreeCity_isRequested() async {
        let newYork = FreeTransitCity.newYork.centre
        let jfk = GeoPoint(latitude: 40.6413, longitude: -73.7781)
        viewModel.selectTravelMode(.transit)

        for (index, trip) in [(GeoPoint.home, kyiv), (newYork, jfk)].enumerated() {
            await fix(trip.0)
            viewModel.setDestination(trip.1)

            XCTAssertEqual(viewModel.routeState, .loading)
            await wait { self.routes.calls.count == index + 1 }
            XCTAssertEqual(routes.calls.last, .init(origin: trip.0, destination: trip.1, mode: .transit))
        }
    }

    func testWalkingAndDriving_areNeverLocked() async {
        await fix()
        viewModel.setDestination(.work)
        await wait { self.routes.calls.count == 1 }

        viewModel.selectTravelMode(.driving)
        await wait { self.routes.calls.count == 2 }

        XCTAssertEqual(routes.calls.map(\.mode), [.walking, .driving])
        XCTAssertEqual(viewModel.routeState, .loading)
    }

    func testModeAndDestinationChanges_enterAndLeaveTheLockedState() async {
        await lockTransit()

        viewModel.selectTravelMode(.walking)
        XCTAssertEqual(viewModel.routeState, .loading)
        viewModel.selectTravelMode(.transit)
        XCTAssertEqual(viewModel.routeState, .transitLocked)
        viewModel.setDestination(kyiv)
        XCTAssertEqual(viewModel.routeState, .loading)
        viewModel.setDestination(.work)
        XCTAssertEqual(viewModel.routeState, .transitLocked)
        viewModel.clearDestination()
        XCTAssertEqual(viewModel.routeState, .idle)
    }

    func testRetry_staysLockedWithoutARequest() async {
        await lockTransit()

        viewModel.retryRoute()
        await settle()

        XCTAssertEqual(viewModel.routeState, .transitLocked)
        XCTAssertEqual(routes.calls, [])
    }

    func testLocking_cancelsTheRunningRequestAndDropsItsLateAnswer() async {
        await fix()
        viewModel.setDestination(.work)
        await wait { self.routes.isPending(0) }

        viewModel.selectTravelMode(.transit)
        XCTAssertEqual(viewModel.routeState, .transitLocked)
        await answer(0, .walking)
        await settle()

        XCTAssertTrue(routes.cancelled.contains(0))
        XCTAssertEqual(viewModel.routeState, .transitLocked)
        XCTAssertEqual(viewModel.routeSegments, [])
        XCTAssertEqual(store.saves, [])
    }

    func testLocking_clearsTheDrawnRoute() async {
        await fix()
        viewModel.setDestination(.work)
        await answer(0, .walking)
        await wait { self.viewModel.routeState == .loaded(self.route(.walking)) }
        XCTAssertFalse(viewModel.routeSegments.isEmpty)

        viewModel.selectTravelMode(.transit)

        XCTAssertEqual(viewModel.routeState, .transitLocked)
        XCTAssertEqual(viewModel.routeSegments, [])
    }

    func testDestinationChosenBeforeAFix_isLockedWhenTheFixArrives() async {
        viewModel.selectTravelMode(.transit)
        viewModel.setDestination(.work)
        XCTAssertEqual(viewModel.routeState, .waitingForLocation)

        await fix()

        XCTAssertEqual(viewModel.routeState, .transitLocked)
        XCTAssertEqual(routes.calls, [])
    }

    func testTransitAccessChanged_whileStillLocked_doesNothing() async {
        await lockTransit()

        viewModel.transitAccessChanged()
        await settle()

        XCTAssertEqual(viewModel.routeState, .transitLocked)
        XCTAssertEqual(routes.calls, [])
    }

    func testTransitAccessChanged_afterUnlock_requestsAndSavesTheRoute() async {
        await lockTransit()
        isWorldwide = true

        viewModel.transitAccessChanged()

        XCTAssertEqual(viewModel.routeState, .loading)
        await answer(0, .transit)
        XCTAssertEqual(routes.calls, [.init(origin: .home, destination: .work, mode: .transit)])
        await wait { self.store.saves.count == 1 }
    }

    func testTransitAccessChanged_whenNotLocked_requestsNothing() async {
        isWorldwide = true
        viewModel.transitAccessChanged()
        XCTAssertEqual(viewModel.routeState, .idle)

        await fix()
        viewModel.selectTravelMode(.transit)
        viewModel.setDestination(.work)
        await wait { self.routes.isPending(0) }
        viewModel.transitAccessChanged()
        await answer(0, .transit)
        await wait { self.viewModel.routeState == .loaded(self.route(.transit)) }

        // Losing access leaves the route that is already there.
        isWorldwide = false
        viewModel.transitAccessChanged()
        await settle()

        XCTAssertEqual(viewModel.routeState, .loaded(route(.transit)))
        XCTAssertEqual(routes.calls.count, 1)
    }
}
