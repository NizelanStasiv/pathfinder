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

    func testMapUnavailable_hidesOnlyTheHintWithoutDestination() async throws {
        for (destination, isMapAvailable, expected) in [
            (nil, true, "Touch and hold"),
            (nil, false, "Anchor"),
            (GeoPoint.work, false, "Allow location access")
        ] as [(GeoPoint?, Bool, String)] {
            hosted?.tearDown()
            // The anchor shows that the screen was drawn when the panel is empty.
            let hosted = try HostedView(VStack {
                Text(verbatim: "Anchor")
                RoutePanelView(
                    destination: destination,
                    state: destination == nil ? .idle : .waitingForLocation,
                    mode: .walking,
                    isLocationBlocked: destination != nil,
                    isLocationUnavailable: false,
                    isMapAvailable: isMapAvailable,
                    onClear: {}, onRetry: {}, onOpenInAppleMaps: {}, onSetDestinationAtCentre: {}
                )
            })
            self.hosted = hosted
            func shown() -> String { hosted.recognizedText().replacingOccurrences(of: "\n", with: " ") }

            let found = await hosted.waitUntil { shown().contains(expected) }

            XCTAssertTrue(found, shown())
            XCTAssertEqual(shown().contains("Touch and hold"), destination == nil && isMapAvailable, shown())
        }
    }

    func testRestricted_doesNotAskToAllowAccess() async throws {
        let restricted = try await text(restricted: true, expecting: "restricted on this device")
        XCTAssertFalse(restricted.contains("Allow location access"), restricted)

        let denied = try await text(restricted: false, expecting: "Allow location access")
        XCTAssertFalse(denied.contains("restricted"), denied)
    }
}
