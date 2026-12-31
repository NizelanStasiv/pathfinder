import XCTest
@testable import Pathfinder

@MainActor
final class MapTokenViewModelTests: XCTestCase {

    private var tokens: GatedMapboxTokens!

    override func setUp() async throws {
        tokens = GatedMapboxTokens()
    }

    override func tearDown() async throws {
        tokens.answer(.failure(MapboxTokenError.network))
    }

    private func assertEventually(
        _ condition: () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let met = await eventually(condition)
        XCTAssertTrue(met, file: file, line: line)
    }

    /// Starts a load and returns once it waits for the token.
    private func startLoad(_ viewModel: MapTokenViewModel) async -> Task<Void, Never> {
        let task = Task { await viewModel.load() }
        await assertEventually { self.tokens.pendingCount == 1 }
        return task
    }

    func testInit_withoutToken_isIdle_andWithToken_isAvailable() async {
        XCTAssertEqual(MapTokenViewModel(tokens: tokens).state, .idle)
        let viewModel = MapTokenViewModel(tokens: GatedMapboxTokens(current: "pk.a"))
        XCTAssertEqual(viewModel.state, .available)
    }

    func testLoad_withKnownToken_asksForNothing() async {
        let known = GatedMapboxTokens(current: "pk.a")
        let viewModel = MapTokenViewModel(tokens: known)

        await viewModel.load()

        XCTAssertEqual(viewModel.state, .available)
        XCTAssertEqual(known.calls, 0)
        XCTAssertEqual(known.prefetches, 1, "A cached token is still refreshed")
    }

    func testLoad_goesFromLoadingToAvailable() async {
        let viewModel = MapTokenViewModel(tokens: tokens)
        let load = await startLoad(viewModel)
        XCTAssertEqual(viewModel.state, .loading)

        tokens.answer(.success("pk.a"))
        await load.value

        XCTAssertEqual(viewModel.state, .available)
    }

    func testFailureThenRetry_succeeds() async {
        for (thrown, expected) in [
            (MapboxTokenError.network as any Error, MapboxTokenError.network),
            (MapboxTokenError.notConfigured, .notConfigured),
            (URLError(.timedOut), .network)
        ] {
            tokens = GatedMapboxTokens()
            let viewModel = MapTokenViewModel(tokens: tokens)
            let failed = await startLoad(viewModel)
            tokens.answer(.failure(thrown))
            await failed.value
            XCTAssertEqual(viewModel.state, .failed(expected))

            let retry = await startLoad(viewModel)
            XCTAssertEqual(viewModel.state, .loading)
            tokens.answer(.success("pk.a"))
            await retry.value
            XCTAssertEqual(viewModel.state, .available)
        }
    }

    func testCancelledRequest_returnsToIdleAndCanLoadAgain() async {
        let viewModel = MapTokenViewModel(tokens: tokens)
        let load = await startLoad(viewModel)

        tokens.answer(.failure(MapboxTokenError.cancelled))
        await load.value

        XCTAssertEqual(viewModel.state, .idle)
        let again = await startLoad(viewModel)
        tokens.answer(.success("pk.a"))
        await again.value
        XCTAssertEqual(viewModel.state, .available)
    }

    func testConcurrentLoads_shareOneRequestAndBothWaitForIt() async {
        let viewModel = MapTokenViewModel(tokens: tokens)
        let first = await startLoad(viewModel)
        var hasStarted = false
        var isDone = false
        let second = Task {
            hasStarted = true
            await viewModel.load()
            isDone = true
        }
        await assertEventually { hasStarted }
        XCTAssertFalse(isDone)

        tokens.answer(.success("pk.a"))
        await first.value
        await second.value

        XCTAssertEqual(tokens.calls, 1)
        XCTAssertEqual(viewModel.state, .available)
    }

    func testCancellingTheCaller_doesNotCancelTheLoad() async {
        let viewModel = MapTokenViewModel(tokens: tokens)
        let load = await startLoad(viewModel)

        load.cancel()
        XCTAssertEqual(viewModel.state, .loading)
        tokens.answer(.success("pk.a"))
        await load.value

        await assertEventually { viewModel.state == .available }
    }

    func testRefresh_changesStateOnlyOnceATokenExists() async {
        let viewModel = MapTokenViewModel(tokens: tokens)
        viewModel.refresh()
        XCTAssertEqual(viewModel.state, .idle)
        let load = await startLoad(viewModel)
        viewModel.refresh()
        XCTAssertEqual(viewModel.state, .loading)
        tokens.answer(.failure(MapboxTokenError.network))
        await load.value
        viewModel.refresh()
        XCTAssertEqual(viewModel.state, .failed(.network))

        tokens.currentToken = "pk.a"
        viewModel.refresh()

        XCTAssertEqual(viewModel.state, .available)
    }

    func testLoadFailure_afterAnotherCallerGotTheToken_isAvailable() async {
        let viewModel = MapTokenViewModel(tokens: tokens)
        let load = await startLoad(viewModel)

        tokens.currentToken = "pk.a"
        tokens.answer(.failure(MapboxTokenError.network))
        await load.value

        XCTAssertEqual(viewModel.state, .available)
    }
}

/// The token that the main screen's view model hands to the map.
@MainActor
final class MainViewModelMapTokenTests: XCTestCase {

    func testInit_withoutArgument_hasNoToken() {
        XCTAssertEqual(MainViewModel().mapToken.state, .idle)
    }

    func testInit_fromServices_usesTheirTokens() {
        var services = MainScreenServices()
        services.mapboxTokens = FixedMapboxTokens("pk.a")

        let viewModel = MainViewModel(services: services, currentUserID: { nil }, hasWorldwideTransit: { true })

        XCTAssertEqual(viewModel.mapToken.state, .available)
    }

    func testFinishedRoute_refreshesTheMapToken() async {
        let results: [Result<TravelRoute, any Error>] = [
            .success(TravelRoute(mode: .walking, geometry: [.home, .work], duration: 60, distance: 1)),
            .failure(RouteError.network)
        ]
        for result in results {
            let tokens = GatedMapboxTokens()
            let routes = FakeRouteProvider()
            let locations = FakeLocationProvider()
            let viewModel = MainViewModel(routeProvider: routes, locationProvider: locations, mapboxTokens: tokens)
            let observation = Task { await viewModel.observeLocation() }
            defer { observation.cancel() }
            let observed = await eventually { locations.isObserved }
            XCTAssertTrue(observed)
            locations.send(LocationSnapshot(authorization: .authorized, location: .home))
            let located = await eventually { viewModel.location.location == .home }
            XCTAssertTrue(located)
            viewModel.setDestination(.work)
            let requested = await eventually { routes.isPending(0) }
            XCTAssertTrue(requested)
            // The route request fetched the token.
            tokens.currentToken = "pk.a"
            XCTAssertEqual(viewModel.mapToken.state, .idle)

            routes.answer(0, with: result)

            let refreshed = await eventually { viewModel.mapToken.state == .available }
            XCTAssertTrue(refreshed)
        }
    }

    func testOfflineMapsOpenedWithoutBounds_followTheMapUntilTheSheetCloses() {
        let viewModel = MainViewModel()
        viewModel.prepareOfflineMaps()
        XCTAssertNil(viewModel.offlineMaps.selectedBounds)

        viewModel.visibleBoundsChanged(.box())
        XCTAssertEqual(viewModel.offlineMaps.selectedBounds, .box())
        viewModel.visibleBoundsChanged(.box(south: 49))
        XCTAssertEqual(viewModel.offlineMaps.selectedBounds, .box(south: 49))

        viewModel.offlineMaps.sheetClosed()
        viewModel.visibleBoundsChanged(.box(south: 48))
        XCTAssertEqual(viewModel.offlineMaps.selectedBounds, .box(south: 49))
    }

    func testOfflineMapsOpenedWithBounds_keepThatSelection() {
        let viewModel = MainViewModel()
        viewModel.visibleBoundsChanged(.box())
        viewModel.prepareOfflineMaps()

        viewModel.visibleBoundsChanged(.box(south: 49))

        XCTAssertEqual(viewModel.offlineMaps.selectedBounds, .box())
    }
}
