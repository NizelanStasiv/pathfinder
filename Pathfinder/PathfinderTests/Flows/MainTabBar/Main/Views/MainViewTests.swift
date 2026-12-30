import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class MainViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    func testPlaceholderRendering_createsNoMapboxViewEvenWithRoute() async throws {
        let locations = FakeLocationProvider()
        let viewModel = MainViewModel(locationProvider: locations)
        let hosted = try HostedView(MainView(viewModel: viewModel, mapRendering: .placeholder))
        self.hosted = hosted
        let appeared = await hosted.waitUntil { locations.isObserved }
        XCTAssertTrue(appeared, "The view did not start observing the location")

        locations.send(LocationSnapshot(authorization: .authorized, location: .home))
        // Choosing before the snapshot arrives would ask for access again.
        let updated = await hosted.waitUntil { viewModel.location.location == .home }
        XCTAssertTrue(updated)
        viewModel.setDestination(.work)
        let drawn = await hosted.waitUntil { hosted.recognizedText().contains("Walking") }

        XCTAssertTrue(drawn, hosted.recognizedText())
        XCTAssertEqual(locations.authorizationRequests, 1)
        XCTAssertFalse(hosted.viewClassNames.isEmpty)
        XCTAssertEqual(hosted.viewClassNames.filter { $0.contains("Mapbox") || $0.contains("MapView") }, [])
    }

    func testPurchaseWhileHosted_requestsTheLockedTransitRoute() async throws {
        let locations = FakeLocationProvider()
        let routes = FakeRouteProvider()
        let premium = PremiumStatus(store: FakePremiumStore())
        let viewModel = MainViewModel(
            routeProvider: routes,
            locationProvider: locations,
            hasWorldwideTransit: { premium.plan(for: "user-1") == .pro }
        )
        let hosted = try HostedView(MainView(viewModel: viewModel, mapRendering: .placeholder))
        self.hosted = hosted
        let observing = await hosted.waitUntil { locations.isObserved }
        XCTAssertTrue(observing)
        locations.send(LocationSnapshot(authorization: .authorized, location: .home))
        let located = await hosted.waitUntil { viewModel.location.location == .home }
        XCTAssertTrue(located)
        viewModel.selectTravelMode(.transit)
        viewModel.setDestination(.work)
        let locked = await hosted.waitUntil { hosted.recognizedText().contains("See Pathfinder Pro") }
        XCTAssertTrue(locked, hosted.recognizedText())
        XCTAssertEqual(routes.calls, [])

        try await premium.activate(.pro, for: "user-1")

        let requested = await hosted.waitUntil { routes.isPending(0) }
        XCTAssertTrue(requested)
        routes.answer(0, with: .failure(RouteError.cancelled))
    }

    /// Transitous requires the credit wherever its routes are on screen.
    func testAttribution_isOnScreenOnlyWithATransitRoute() async throws {
        let locations = FakeLocationProvider()
        let routes = FakeRouteProvider()
        let viewModel = MainViewModel(routeProvider: routes, locationProvider: locations)
        let hosted = try HostedView(MainView(viewModel: viewModel, mapRendering: .placeholder))
        self.hosted = hosted
        let observing = await hosted.waitUntil { locations.isObserved }
        XCTAssertTrue(observing)
        locations.send(LocationSnapshot(authorization: .authorized, location: .home))
        let located = await hosted.waitUntil { viewModel.location.location == .home }
        XCTAssertTrue(located)

        for (index, mode) in [TravelMode.transit, .walking].enumerated() {
            viewModel.selectTravelMode(mode)
            if index == 0 {
                viewModel.setDestination(.work)
            }
            let requested = await hosted.waitUntil { routes.isPending(index) }
            XCTAssertTrue(requested)
            routes.answer(index, with: .success(
                TravelRoute(mode: mode, geometry: [.home, .work], duration: 600, distance: nil)
            ))

            let isTransit = mode == .transit
            let shown = await hosted.waitUntil {
                let text = hosted.recognizedText()
                return text.contains("About 10 min") && text.contains("Transit data") == isTransit
            }
            XCTAssertTrue(shown, "\(mode): \(hosted.recognizedText())")
        }
    }
}
