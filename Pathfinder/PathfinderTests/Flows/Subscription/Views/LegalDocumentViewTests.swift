import SwiftUI
import XCTest
@testable import Pathfinder

@MainActor
final class LegalDocumentViewTests: XCTestCase {

    private var hosted: HostedView?

    override func tearDown() async throws {
        hosted?.tearDown()
        hosted = nil
    }

    func testScreen_showsTheTitleAndPlaceholderText() async throws {
        for document in LegalDocument.allCases {
            let hosted = try HostedView(NavigationStack { LegalDocumentView(document: document) })
            self.hosted = hosted

            let shown = await hosted.waitUntil {
                hosted.visibleNavigationTitles == [document.title]
                    && hosted.recognizedText().contains("Lorem ipsum")
            }

            XCTAssertTrue(shown, hosted.recognizedText())
            hosted.tearDown()
        }
    }
}
