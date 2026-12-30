import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class AuthenticationViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    func testScreen_tellsWhatAGuestGoesWithout() async throws {
        let hosted = try HostedView(AuthenticationView())
        self.hosted = hosted

        let shown = await hosted.waitUntil {
            let text = hosted.recognizedText().replacingOccurrences(of: "\n", with: " ")
            return text.contains("Without signing in") && text.contains("path history")
        }

        XCTAssertTrue(shown, hosted.recognizedText())
    }
}
