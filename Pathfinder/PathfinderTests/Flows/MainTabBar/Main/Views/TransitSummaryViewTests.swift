import SwiftUI
import XCTest
@testable import Pathfinder

/// A saved journey must not speak about departures as if they were current.
@MainActor
final class TransitSummaryViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    private func text(departingIn seconds: TimeInterval, isSaved: Bool, expecting: String) async throws -> String {
        hosted?.tearDown()
        let departure = Date.now.addingTimeInterval(seconds)
        let route = TravelRoute(
            mode: .transit, geometry: [.home, .work], duration: 600, distance: nil,
            legs: [TransitLeg(
                kind: .bus, lineName: "24", headsign: nil, fromName: nil, toName: nil,
                departure: departure, arrival: departure.addingTimeInterval(600), duration: 600,
                isRealTime: false, geometry: [.home, .work]
            )],
            departure: departure, arrival: departure.addingTimeInterval(600)
        )
        let hosted = try HostedView(ScrollView {
            TransitSummaryView(route: route, onRetry: {}, onOpenInAppleMaps: {}, isSaved: isSaved)
        })
        self.hosted = hosted
        func shown() -> String { hosted.recognizedText().replacingOccurrences(of: "\n", with: " ") }
        let found = await hosted.waitUntil { shown().contains(expecting) }
        XCTAssertTrue(found, shown())
        return shown()
    }

    func testPastDeparture_liveOffersRetry_savedExplainsTheTimes() async throws {
        let live = try await text(departingIn: -3_600, isSaved: false, expecting: "departure has passed")
        XCTAssertTrue(live.contains("Retry"), live)
        XCTAssertFalse(live.contains("Find current departures"), live)

        let saved = try await text(departingIn: -3_600, isSaved: true, expecting: "Find current departures")
        XCTAssertTrue(saved.contains("when the path was saved"), saved)
        XCTAssertFalse(saved.contains("has passed"), saved)
        XCTAssertFalse(saved.contains("Retry"), saved)
        XCTAssertFalse(saved.contains("from the timetable"), saved)
    }

    func testFutureDeparture_liveCountsDown_savedDoesNot() async throws {
        let live = try await text(departingIn: 1_800, isSaved: false, expecting: "Leaves in")
        XCTAssertTrue(live.contains("from the timetable"), live)

        let saved = try await text(departingIn: 1_800, isSaved: true, expecting: "Find current departures")
        XCTAssertFalse(saved.contains("Leaves"), saved)
    }
}
