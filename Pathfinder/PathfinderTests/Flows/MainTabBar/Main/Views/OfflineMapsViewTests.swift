import SwiftUI
import XCTest
@testable import Pathfinder

/// The disabled state of Download is not readable in this unit test host, so
/// only the message is checked.
@MainActor
final class OfflineMapsViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    func testMessage_saysTheMapIsNotAvailableOnlyWithoutAMap() async throws {
        for isMapAvailable in [false, true] {
            hosted?.tearDown()
            let viewModel = OfflineMapsViewModel(provider: FakeOfflineMapProvider())
            viewModel.select(.box())
            let hosted = try HostedView(OfflineMapsView(
                viewModel: viewModel,
                onSelect: { _ in },
                isMapAvailable: isMapAvailable
            ))
            self.hosted = hosted
            func shown() -> String { hosted.recognizedText().replacingOccurrences(of: "\n", with: " ") }

            let drawn = await hosted.waitUntil {
                shown().contains("No offline maps yet") && shown().contains("Download")
            }

            XCTAssertTrue(drawn, shown())
            XCTAssertEqual(shown().contains("The map is not available yet"), !isMapAvailable, shown())
            let attachment = XCTAttachment(image: hosted.screenshot())
            attachment.name = "Offline maps, map available \(isMapAvailable)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
