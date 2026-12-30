import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class OnboardingViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    func testHostedJourney_afterArrival_advancesToTheNextLeg() async throws {
        // One short street in the middle of the map, so a leg takes the
        // minimum of 2.5 seconds.
        let map = StreetMapFixtures.map(
            nodes: [CGPoint(x: 450, y: 500), CGPoint(x: 550, y: 500)], edges: [(0, 1)]
        )
        let viewModel = OnboardingViewModel(map: map, randomNumberGenerator: SeededRandomNumberGenerator(seed: 1))
        let hosted = try HostedView(OnboardingView(viewModel: viewModel, onLogin: {}, onContinueAsGuest: {}))
        self.hosted = hosted
        let started = await hosted.waitUntil { viewModel.currentLeg != nil }
        XCTAssertTrue(started, "The layout never produced a leg")
        let first = try XCTUnwrap(viewModel.currentLeg)

        let advanced = await hosted.waitUntil(timeout: 20) { viewModel.currentLeg?.id != first.id }

        XCTAssertTrue(advanced, "The arrival timer did not advance the journey")
        let second = try XCTUnwrap(viewModel.currentLeg)
        XCTAssertEqual(second.route.nodes.first, first.route.nodes.last)
        XCTAssertEqual(viewModel.previousLeg?.id, first.id)
        XCTAssertGreaterThanOrEqual(second.startDate.timeIntervalSince(first.startDate), first.totalDuration - 0.05)
    }
}
