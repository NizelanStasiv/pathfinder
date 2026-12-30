import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class RoutePanelViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    private func text(restricted: Bool, expecting expected: String) async throws -> String {
        hosted?.tearDown()
        let hosted = try HostedView(RoutePanelView(
            destination: .work,
            state: .waitingForLocation,
            mode: .walking,
            isLocationBlocked: true,
            isLocationUnavailable: false,
            isLocationRestricted: restricted,
            onClear: {}, onRetry: {}, onOpenInAppleMaps: {}, onSetDestinationAtCentre: {}
        ))
        self.hosted = hosted
        func shown() -> String { hosted.recognizedText().replacingOccurrences(of: "\n", with: " ") }
        let found = await hosted.waitUntil { shown().contains(expected) }
        XCTAssertTrue(found, shown())
        return shown()
    }

    func testTransitLocked_offersThePlanAndAppleMapsButNoRetry() async throws {
        let hosted = try HostedView(RoutePanelView(
            destination: .work,
            state: .transitLocked,
            mode: .transit,
            isLocationBlocked: false,
            isLocationUnavailable: false,
            isLocationRestricted: false,
            onClear: {}, onRetry: {}, onOpenInAppleMaps: {}, onSetDestinationAtCentre: {}
        ))
        self.hosted = hosted
        func shown() -> String { hosted.recognizedText().replacingOccurrences(of: "\n", with: " ") }

        let found = await hosted.waitUntil {
            let text = shown()
            return ["Free public transport routes cover Kyiv", "See Pathfinder Pro", "Open in Apple Maps"]
                .allSatisfy(text.contains)
        }

        XCTAssertTrue(found, shown())
        XCTAssertFalse(shown().contains("Retry"), shown())
    }

    func testRestricted_doesNotAskToAllowAccess() async throws {
        let restricted = try await text(restricted: true, expecting: "restricted on this device")
        XCTAssertFalse(restricted.contains("Allow location access"), restricted)

        let denied = try await text(restricted: false, expecting: "Allow location access")
        XCTAssertFalse(denied.contains("restricted"), denied)
    }
}
